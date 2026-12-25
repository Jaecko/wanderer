local _, ns = ...
local L = ns.L

-- A reputation in defeats: whose defeat raises a faction (ReputationData.lua), how many are left to the next standing, where; under
-- the faction chosen in the side pane (SideData.lua gives the rows, Side.lua draws them).

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin
local Clean, Safe = U and U.Clean, U and U.Safe

local MAP, GAIN, CAP, LOW, HIGH, WHO = 1, 2, 3, 4, 5, 6 -- (a row of the data)

local function Place(row)
	if row[MAP] < 0 then return U.AreaName(-row[MAP]) end
	return U.MapName(row[MAP])
end

-- Its creatures' names, each once, those met the most first.
local function Names(row)
	local names, seen = {}, {}
	for _, id in ipairs(row[WHO]) do
		local name = W.CreatureName(id)
		if name and not seen[name] then
			seen[name] = true
			names[#names + 1] = name
		end
	end
	return names
end

local function Levels(row)
	return row[LOW] == row[HIGH] and L.REP_LEVEL:format(row[LOW]) or L.REP_LEVELS:format(row[LOW], row[HIGH])
end

local function Gain(value) return "+" .. (value % 1 == 0 and ("%d"):format(value) or (tostring(value):gsub("%.", L.REP_POINT))) end

-- Where they live, on the atlas of the Maps module; without it, the way to the first of them.
local function Points(row)
	local points = {}
	for at = 1, #(row.at or {}) - 1, 2 do points[#points + 1] = { row.at[at] / 1000, row.at[at + 1] / 1000 } end
	return points
end
local function Atlas()
	local maps = _G.WandererMaps
	return type(maps) == "table" and maps.ShowHabitat and maps.AtlasOn and maps.AtlasOn() and maps or nil
end
local function Show(row, title)
	local points = Points(row)
	if not points[1] then return end
	local maps = Atlas()
	if maps and maps.ShowHabitat("reputation", title, { { map = row[MAP], points = points } }) then return end
	if not U.Go(row[MAP], points[1][1], points[1][2], title) then W.Print(L.NEXT_NO_WAY) end
end

-- The rows for a faction: `reaction` your standing (1 hated ... 8 exalted), `need` the points to the next one, `standing` its name for a
-- reaction. The best first: what you can fight alone, then the elites and what is too strong, then what is grey. nil: nobody known raises it.
function ns.ReputationKills(faction, reaction, need, standing)
	local data = ns.REP_KILLS[faction]
	if not (data and need and need > 0) then return nil end
	local you = Clean(Safe(UnitLevel, "player")) or 1
	local side = Clean(Safe(UnitFactionGroup, "player")) == "Horde" and 2 or 1
	local rows = {}
	for _, row in ipairs(data) do
		local open = (not row.side or row.side == side) and reaction - 1 <= row[CAP]
		if open and row.via then
			local _, theirs = U.Faction(row.via[1])
			open = (theirs or 1) - 1 <= row.via[2]
		end
		if open then
			local names, place = Names(row), Place(row) or "?"
			local title = #names > 1 and L.REP_AND_OTHERS:format(names[1], #names - 1) or names[1] or "?"
			local grey, strong = row[HIGH] <= U.GreyLevel(you), row[LOW] > you + 4
			local kills = math.ceil(need / row[GAIN])
			local tip = { title, { place .. " · " .. Levels(row) .. (row.elite and (" · " .. L.REP_ELITE) or ""), Skin.RGB("text") } }
			if #names > 1 then tip[#tip + 1] = { table.concat(names, ", "), Skin.RGB("soft") } end
			tip[#tip + 1] = { L.REP_EACH:format(Gain(row[GAIN])) .. (row[CAP] < 7 and standing(row[CAP] + 1) and (" " .. L.REP_UNTIL:format(standing(row[CAP] + 1))) or ""), Skin.RGB("good") }
			if row.via then tip[#tip + 1] = { L.REP_VIA:format((U.Faction(row.via[1])) or "?"), Skin.RGB("soft") } end
			local lowers = {}
			for _, id in ipairs(row.loss or {}) do lowers[#lowers + 1] = (U.Faction(id)) end
			if lowers[1] then tip[#tip + 1] = { L.REP_LOWERS:format(table.concat(lowers, ", ")), Skin.RGB("bad") } end
			if grey then tip[#tip + 1] = { L.REP_GREY_TIP, Skin.RGB("soft") } elseif strong then tip[#tip + 1] = { L.REP_STRONG_TIP, Skin.RGB("bad") } end
			if row.at then tip[#tip + 1] = { Atlas() and L.REP_ATLAS or L.REP_GO, Skin.RGB("gold") } end
			rows[#rows + 1] = { title = title, note = place .. " · " .. Levels(row) .. (row.elite and (" · " .. L.REP_ELITE) or "") .. " · " .. Gain(row[GAIN]),
				value = grey and L.REP_GREY or (kills == 1 and L.REP_KILLS_ONE or L.REP_KILLS):format(U.Thousands(kills)),
				role = (grey or strong) and "muted" or "text", noteRole = strong and "bad" or "soft", tip = tip, lowers = lowers[1] and L.REP_LOWERS:format(table.concat(lowers, ", ")) or nil,
				run = row.at and function() Show(row, title) end or nil,
				order = (grey and 2) or ((strong or row.elite) and 1) or 0, gain = row[GAIN], low = row[LOW] }
		end
	end
	table.sort(rows, function(a, b)
		if a.order ~= b.order then return a.order < b.order end
		if a.gain ~= b.gain then return a.gain > b.gain end
		if a.low ~= b.low then return a.low < b.low end
		return a.note < b.note
	end)
	return { title = L.REP_TITLE, rows = rows, none = L.REP_NONE }
end
