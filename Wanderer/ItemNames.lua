local _, ns = ...
local U = ns.Util

-- An item's name for a screen, never its number. The game knows an item's name only once it has it in memory:
-- Util.ItemLabel(id, redraw) gives the name at once when it does; else the name kept from an earlier time (the
-- account's, WandererDB.itemNames), else a discreet "..."; it asks the game for the item once and, when
-- GET_ITEM_INFO_RECEIVED comes, remembers the name and calls redraw() (the same function from a line drawn
-- again is called once, not once per drawing). Second value: whether the name is the game's, known now.
-- Util.ItemIDByName(name): the other way round, from the names kept.

local WAITING = "..."
local RETRY_AFTER = 60 -- seconds before an item the game could not give is asked for again
local KEPT_MOST = 800 -- names kept: past it, the oldest half is let go

local asked = {} -- item id -> when it was asked (an answer still to come, for a minute at most)
local failed = {} -- item id -> when the game said it has none
local waiting = {} -- item id -> { [redraw] = true }
local watcher
local byName -- name -> item id, from the names kept (made when first asked for)

local function Kept(create)
	local root = ns.root
	if type(root) ~= "table" then return nil end
	if create then root.itemNames = type(root.itemNames) == "table" and root.itemNames or {} end
	return type(root.itemNames) == "table" and root.itemNames or nil
end

local function Remember(id, name)
	local kept = Kept(true)
	if not kept then return end
	local entry = kept[id]
	if type(entry) == "table" and entry.name == name then return end
	kept[id] = { name = name, at = time() }
	if byName then byName[name] = id end
	local total = 0
	for _ in pairs(kept) do total = total + 1 end
	if total > KEPT_MOST then
		local ages = {}
		for _, value in pairs(kept) do if type(value) == "table" then ages[#ages + 1] = value.at or 0 end end
		table.sort(ages)
		local cut = ages[math.floor(#ages / 2)] or 0
		for key, value in pairs(kept) do
			if key ~= id and (type(value) ~= "table" or (value.at or 0) <= cut) then kept[key] = nil end
		end
	end
end

local function Received(_, _, id, success)
	if not asked[id] then return end
	asked[id] = nil
	local name = U.ItemName(id)
	if name then Remember(id, name) elseif not success then failed[id] = time() end
	local redraws = waiting[id]
	waiting[id] = nil
	if not redraws then return end
	for redraw in pairs(redraws) do pcall(redraw, id, name) end
end

local function Watch()
	if watcher then return end
	watcher = CreateFrame("Frame")
	-- (the answer to a load asked for comes by the second; the first one there is taken)
	watcher:RegisterEvent("GET_ITEM_INFO_RECEIVED")
	pcall(watcher.RegisterEvent, watcher, "ITEM_DATA_LOAD_RESULT")
	watcher:SetScript("OnEvent", Received)
end

-- A name kept from an earlier time (nil: none).
function U.KeptItemName(id)
	local kept = Kept()
	local entry = kept and kept[id]
	return type(entry) == "table" and type(entry.name) == "string" and entry.name or nil
end

-- The item of this name: the game's answer when it has the item at hand, else one of the names kept; nil: unknown.
function U.ItemIDByName(name)
	if type(name) ~= "string" or name == "" then return nil end
	local id = tonumber(U.Clean((U.ItemInstant(name))))
	if id then return id end
	if not byName then
		byName = {}
		for kept, entry in pairs(Kept() or {}) do
			if type(entry) == "table" and type(entry.name) == "string" then byName[entry.name] = kept end
		end
	end
	return byName[name]
end

function U.ItemLabel(id, redraw)
	id = tonumber(id)
	if not id then return WAITING, false end
	local name = U.ItemName(id)
	if name then
		Remember(id, name)
		return name, true
	end
	local kept = U.KeptItemName(id)
	local now = time()
	local waited = asked[id] and now - asked[id] < RETRY_AFTER
	if not waited and not (failed[id] and now - failed[id] < RETRY_AFTER) then
		Watch()
		asked[id], failed[id] = now, nil
		U.LoadItem(id)
	end
	if type(redraw) == "function" and asked[id] and not failed[id] then
		waiting[id] = waiting[id] or {}
		waiting[id][redraw] = true
	end
	return kept or WAITING, false
end
