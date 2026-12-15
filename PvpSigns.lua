local _, ns = ...

-- Flagged for PvP, seen before you strike: the sign of their side (the game's crest) on the nameplate of every
-- character whose fight would flag you too: a creature, a guard or a player that is not of your side. Friends carry
-- none, players included (asked by the user, 2026-12-15: a town would be full of them). At the left of the health bar, past the game's raid symbol and elite sign; over the head while Wanderer
-- keeps the bar unseen (out of a fight: that is when it matters). Nothing in dungeons, raids and battlegrounds.
-- With another addon's nameplates: beside their health bar, when it is found.

local U = ns.Util
local Safe, Clean = U.Safe, U.Clean

local BAR_SIZE, HEAD_SIZE = 24, 26
local HEAD_UP = 16 -- over the head: above the small name Wanderer may write there
local RAID_ROOM, ELITE_ROOM = 24, 22 -- the game's own signs at the left of the bar

local signs = setmetatable({}, { __mode = "k" }) -- plate -> its sign
local sides = setmetatable({}, { __mode = "k" }) -- plate -> the side drawn, false for none (read once, see Forget)

local function On()
	local db = ns.db
	return db and db.enabled and db.pvpSigns and not (ns.zone == "dungeon" or ns.zone == "raid" or ns.zone == "pvp")
end

-- The side of a character to beware of ("Alliance", "Horde", "FFA"), false when there is none; nil when the game
-- hides it for now (what was known of it stays).
local function Side(unit)
	local flagged, free = Safe(_G.UnitIsPVP, unit), Safe(_G.UnitIsPVPFreeForAll, unit)
	if U.IsSecret(flagged) or U.IsSecret(free) then return nil end
	if not (flagged or free) or Clean(Safe(UnitIsUnit, unit, "player")) then return false end
	if Clean(Safe(_G.UnitIsFriend, "player", unit)) then return false end
	-- (flagged without a side of the two: the sign of the free for all)
	local side = ns.PortraitPvpSide(unit) or "FFA"
	-- (of your side, whatever the game says of a friend at this moment: a duel)
	if side == Clean(Safe(UnitFactionGroup, "player")) then return false end
	return side
end
ns.PvpSide = Side

local function Hide(plate)
	local sign = signs[plate]
	if sign then sign:Hide() end
end

-- One plate's sign, drawn and placed (Plates.lua asks at each of its looks: only the place is read again then).
function ns.DrawPvpSign(plate, unit)
	if type(plate) ~= "table" or (plate.IsForbidden and plate:IsForbidden()) then return end
	if not On() then return Hide(plate) end
	local side = sides[plate]
	if side == nil then
		side = Side(unit)
		sides[plate] = side
	end
	if not side then return Hide(plate) end
	local quiet = ns.IsPlateQuiet(plate)
	-- (the label stands there and says it)
	if quiet and ns.LabelPlate() == plate then return Hide(plate) end
	local bar = not quiet and ns.HealthBands.PlateBar(unit, ns.Yields ~= nil and ns.Yields("nameplates") ~= nil) or nil
	if not (quiet or bar) then return Hide(plate) end
	local sign = signs[plate]
	if not sign then
		sign = plate:CreateTexture(nil, "OVERLAY")
		signs[plate] = sign
	end
	if sign.side ~= side then
		sign.side = side
		if not ns.DrawPvpSide(sign, side) then return Hide(plate) end
	end
	local room = 0
	if bar then
		local rank = Clean(Safe(UnitClassification, unit))
		if Clean(Safe(GetRaidTargetIndex, unit)) then room = room + RAID_ROOM end
		if rank == "elite" or rank == "rareelite" or rank == "rare" or rank == "worldboss" then room = room + ELITE_ROOM end
	end
	if sign.bar ~= bar or sign.room ~= room or not sign.placed then
		sign.bar, sign.room, sign.placed = bar, room, true
		sign:ClearAllPoints()
		if bar then
			sign:SetSize(BAR_SIZE, BAR_SIZE)
			sign:SetPoint("RIGHT", bar, "LEFT", -4 - room, 0)
		else
			sign:SetSize(HEAD_SIZE, HEAD_SIZE)
			sign:SetPoint("BOTTOM", plate, "BOTTOM", 0, HEAD_UP)
		end
	end
	sign:Show()
end

local function UnitOf(plate)
	return plate.namePlateUnitToken or (type(plate.UnitFrame) == "table" and plate.UnitFrame.unit) or nil
end

-- Every plate read again (an option, a zone, a raid symbol, a fight).
function ns.RefreshPvpSigns()
	wipe(sides)
	for _, plate in ipairs(C_NamePlate and Safe(C_NamePlate.GetNamePlates) or {}) do
		local unit = UnitOf(plate)
		if unit then ns.DrawPvpSign(plate, unit) else Hide(plate) end
	end
end

function ns.InitPvpSigns()
	local events = CreateFrame("Frame")
	for _, event in ipairs({ "NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED", "UNIT_FACTION", "RAID_TARGET_UPDATE",
		"PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }) do
		pcall(events.RegisterEvent, events, event)
	end
	local soon = false
	events:SetScript("OnEvent", function(_, event, unit)
		if event == "NAME_PLATE_UNIT_ADDED" or event == "NAME_PLATE_UNIT_REMOVED" or event == "UNIT_FACTION" then
			unit = Clean(unit)
			-- (your own side or flag changed: who is a friend, too)
			if unit ~= "player" then
				local plate = unit and C_NamePlate and Safe(C_NamePlate.GetNamePlateForUnit, unit)
				if type(plate) ~= "table" then return end
				-- (a flag the game hides at this moment: what was known stays, for the same character only)
				local known = event == "UNIT_FACTION" and sides[plate] or nil
				sides[plate] = nil
				if event == "NAME_PLATE_UNIT_REMOVED" then return Hide(plate) end
				ns.DrawPvpSign(plate, unit)
				if sides[plate] == nil and known then
					sides[plate] = known
					ns.DrawPvpSign(plate, unit)
				end
				return
			end
		end
		-- (a fight, a symbol: once the plates have changed)
		if soon then return end
		soon = true
		C_Timer.After(0.3, function()
			soon = false
			for _, plate in ipairs(C_NamePlate and Safe(C_NamePlate.GetNamePlates) or {}) do
				local shown = UnitOf(plate)
				if unit == "player" then sides[plate] = nil end
				if shown then ns.DrawPvpSign(plate, shown) end
			end
		end)
	end)
	ns.RefreshPvpSigns()
end
