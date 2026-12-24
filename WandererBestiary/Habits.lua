local _, ns = ...
local L = ns.L

-- What a creature shrugs off, what it holds back, who fights beside it, its rounds (HabitsData.lua, read the first time a card asks),
-- in words for its card.

local W = Wanderer
local U = W and W.Util

local EMPTY = {}
-- What stops a creature, each by its letter in the data, in the order it is said (IMMUNE_<letter> in the texts): stun, fear, root,
-- slow, silence, polymorph, sleep, incapacitate, bleed, poison, disarm, banish, turn undead, mind control, taunt.
local ORDER = { "u", "f", "r", "w", "i", "y", "z", "k", "b", "p", "d", "n", "t", "c", "a" }
local HOLDS = { "u", "f", "r", "w", "y" } -- (all of them: nothing holds it, said in one word)
local HELD = { u = true, f = true, r = true, w = true, y = true, z = true, k = true, n = true, t = true, c = true }
local SCHOOLS = 7
local ALIKE, ALL = 3, 4 -- (percent apart, schools: held back alike, said once for all magic)

local habits, rounds
local function Habits(id)
	if not habits then
		habits = U.ReadSource(ns.HABITS_SOURCE) or {}
		ns.HABITS_SOURCE = nil
	end
	return habits[id] or EMPTY
end

-- Its rounds: { [map] = { { { x, y } (0 to 1), ... }, ... } }; nil when it walks none known.
function ns.Rounds(id)
	if not rounds then
		rounds = U.ReadSource(ns.ROUNDS_SOURCE) or {}
		ns.ROUNDS_SOURCE = nil
	end
	if not rounds[id] then return nil end
	local out = {}
	for _, path in ipairs(rounds[id]) do
		local points = {}
		for at = 2, #path - 1, 2 do points[#points + 1] = { path[at] / 1000, path[at + 1] / 1000 } end
		out[path[1]] = out[path[1]] or {}
		table.insert(out[path[1]], points)
	end
	return out
end

local function Has(mask, school) return math.floor((mask or 0) / 2 ^ (school - 1)) % 2 == 1 end

-- What does nothing to it: { words } (empty: nothing known).
function ns.Shrugs(id)
	local row, out = Habits(id), {}
	for school = 1, SCHOOLS do if Has(row.s, school) then out[#out + 1] = L["SCHOOL_" .. school] end end
	local letters = row.m or ""
	local free = true
	for _, letter in ipairs(HOLDS) do free = free and letters:find(letter, 1, true) ~= nil end
	if free then out[#out + 1] = L.IMMUNE_ALL end
	for _, letter in ipairs(ORDER) do
		if letters:find(letter, 1, true) and not (free and HELD[letter]) then out[#out + 1] = L["IMMUNE_" .. letter:upper()] end
	end
	return out
end

-- What it holds back of a spell, on average: "Nature 25%, Frost 10%" (nil: nothing worth saying).
function ns.HoldsBack(id)
	local held = Habits(id).r
	if not held then return nil end
	local out, least, most = {}, 100, 0
	for school = 2, SCHOOLS do
		if held[school] then
			out[#out + 1] = L.HELD_VALUE:format(L["SCHOOL_" .. school], held[school])
			least, most = math.min(least, held[school]), math.max(most, held[school])
		end
	end
	if #out >= ALL and most - least <= ALIKE then return L.HELD_VALUE:format(L.ALL_MAGIC, least) end
	return table.concat(out, ", ")
end

-- The school of its blows, in words (nil: plain ones, that armour stops).
function ns.BlowSchool(id)
	local school = Habits(id).b
	return school and L["SCHOOL_" .. school] or nil
end

-- Who comes with it: { { id, count } }, and its ways, a sentence each.
function ns.Company(id)
	local list, pack = {}, Habits(id).p or EMPTY
	for at = 1, #pack - 1, 2 do if ns.Known(pack[at]) then list[#list + 1] = { id = pack[at], count = pack[at + 1] } end end
	return list
end
function ns.Ways(id)
	local row, out = Habits(id), {}
	if row.n then out[1] = U.Plural(row.n, L.NEAR_ONE, L.NEAR) end
	if row.h then out[#out + 1] = L.CALLS end
	if row.f then out[#out + 1] = row.f > 0 and L.FLEES:format(row.f) or L.FLEES_ANY end
	return out
end
