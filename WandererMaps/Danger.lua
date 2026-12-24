local _, ns = ...
local L = ns.L

-- The careful way (an option): what attacks on sight and is too strong for you, on the line the arrow draws. Said on the arrow
-- before you are in it (its level, how far, the calmer side when there is one), and the route's dots turn red where it stands.
-- A word to read, never a sound nor a notice; nothing on a flight, a boat, nor for a ghost. Where creatures stand:
-- DangerData.lua, by squares; a place it does not know says nothing.

local W = Wanderer
local U = W and W.Util
local Safe, Clean = U and U.Safe, U and U.Clean

local ORDINARY_OVER, ELITE_OVER, ELITE_GROUP = 4, -1, 2 -- levels over yours: too strong (an elite; in a group of three and more)
local GROUP = 3
local SIGHT, SIGHT_MOST = 20, 45 -- yards a creature of your level sees you from (a yard more for each level over yours)
local SPREAD = 14 -- yards: a creature anywhere in its square
local LOOK = 25 -- yards between two looks along the line
local AHEAD = 600 -- yards: farther than that, the arrow says nothing yet
local GAP = 120 -- yards without danger: the end of a stretch
local SIDES = { 120, 200 } -- yards aside, for the calmer way
local FRESH = 1 -- seconds an answer is kept for the arrow

local squares = {} -- continent -> x -> y -> { a = { ordinary, elite }, h = ... }, read when first asked
local SQUARE, HALF = ns.DANGER_SQUARE, ns.DANGER_HALF
local digits = {}
for at = 1, #(ns.DANGER_DIGITS or "") do digits[ns.DANGER_DIGITS:byte(at)] = at - 1 end

local function Column(continent, x)
	local list = squares[continent]
	if not list then
		list = {}
		squares[continent] = list
	end
	local column = list[x]
	if column == nil then
		local text = ns.DANGER[continent] and ns.DANGER[continent][x]
		column = false
		if text then
			column = {}
			for at = 1, #text, 5 do
				local y1, y2, ordinary, elite, side = text:byte(at, at + 4)
				local y = digits[y1] * 64 + digits[y2]
				local square = column[y] or {}
				column[y] = square
				local levels = { digits[ordinary], digits[elite] }
				side = string.char(side)
				if side ~= "h" then square.a = levels end
				if side ~= "a" then square.h = levels end
			end
		end
		list[x] = column
	end
	return column or nil
end

local function On()
	local settings = ns.Settings()
	return settings and settings.enabled and settings.careful and true or false
end

-- You, as the danger sees you: { level, side, elite (an elite's level from which it is too strong) }; nil when nothing is to be said.
local function You()
	if not On() or Clean(Safe(UnitIsGhost, "player")) then return nil end
	local level = tonumber(Clean(Safe(UnitLevel, "player")))
	if not level then return nil end
	local group = (Clean(Safe(GetNumGroupMembers)) or 0) >= GROUP
	return { level = level, side = Clean(Safe(UnitFactionGroup, "player")) == "Horde" and "h" or "a", ordinary = level + ORDINARY_OVER,
		elite = level + (group and ELITE_GROUP or ELITE_OVER) }
end

-- What is too strong for you around a point (ns.Here's order of coordinates): its level and whether it is an elite; nil: nothing.
local function At(you, wx, wy, continent)
	local cx, cy = math.floor(wy / SQUARE) + HALF, math.floor(wx / SQUARE) + HALF
	local level, elite
	for x = cx - 1, cx + 1 do
		local column = Column(continent, x)
		for y = cy - 1, column and cy + 1 or cy - 2 do
			local levels = column[y] and column[y][you.side]
			if levels then
				for kind = 1, 2 do
					local one = levels[kind]
					if one > 0 and one >= (kind == 2 and you.elite or you.ordinary) and (not level or one > level) then
						local dx, dy = (x - HALF + 0.5) * SQUARE - wy, (y - HALF + 0.5) * SQUARE - wx
						local sight = math.min(SIGHT_MOST, SIGHT + math.max(0, one - you.level)) + SPREAD
						if dx * dx + dy * dy <= sight * sight then level, elite = one, kind == 2 end
					end
				end
			end
		end
	end
	return level, elite
end

-- The dangers along a line: the first stretch { from (yards from its start), to, level (its highest), low, elite }, nil when it is calm.
local function Along(you, ax, ay, bx, by, continent, most)
	local dx, dy = bx - ax, by - ay
	local length = math.sqrt(dx * dx + dy * dy)
	local found
	for yards = 0, math.min(length, most or length), LOOK do
		local share = length > 0 and yards / length or 0
		local level, elite = At(you, ax + dx * share, ay + dy * share, continent)
		if level then
			found = found or { from = yards, to = yards, level = level, low = level }
			found.to, found.low = yards, math.min(found.low, level)
			if level >= found.level then found.level, found.elite = level, elite end
		elseif found and yards - found.to >= GAP then break end
	end
	return found
end

-- The calmer side of a stretch: "left", "right", nil when neither is (a corner aside of its middle, then back on the line after it).
local function Calmer(you, ax, ay, bx, by, continent, danger)
	local dx, dy = bx - ax, by - ay
	local length = math.sqrt(dx * dx + dy * dy)
	if length < 1 then return nil end
	dx, dy = dx / length, dy / length
	local middle, back = (danger.from + danger.to) / 2, math.min(length, danger.to + GAP)
	for _, aside in ipairs(SIDES) do
		-- (world: x grows to the west, y to the north: the left of a heading (x, y) is (y, -x))
		for _, side in ipairs({ "left", "right" }) do
			local turn = side == "left" and aside or -aside
			local cx, cy = ax + dx * middle + dy * turn, ay + dy * middle - dx * turn
			if not Along(you, ax, ay, cx, cy, continent) and not Along(you, cx, cy, ax + dx * back, ay + dy * back, continent) then return side end
		end
	end
	return nil
end

-- Whether a point is too dangerous for you (the dots of the route's line): asked once for a drawing, then for each of its dots.
function ns.DangerLook(continent)
	local you = (continent == 0 or continent == 1) and You()
	if not you then return nil end
	return function(wx, wy) return At(you, wx, wy, continent) end
end

-- The danger on the way to what is followed, kept a second: { yards, to, level, low, elite, side, you } or nil.
local told, toldFor, toldAt
function ns.DangerAhead(followed)
	if not followed or followed.member or followed.corpse then return nil end
	local leg = followed.leg
	if leg and leg.kind ~= "walk" then return nil end
	local now = GetTime()
	local key = tostring(followed.map) .. ":" .. tostring(followed.x) .. ":" .. tostring(followed.y)
	if toldFor == key and now - toldAt < FRESH then return told end
	told, toldFor, toldAt = nil, key, now
	local you = You()
	if not you or Clean(Safe(UnitOnTaxi, "player")) then return nil end
	local ax, ay, here = ns.Here()
	local bx, by, instance
	if leg then bx, by, instance = leg.wx, leg.wy, leg.instance else bx, by, instance = ns.WorldOf(followed.map, followed.x, followed.y) end
	if not (ax and bx) or here ~= instance then return nil end
	local danger = Along(you, ax, ay, bx, by, here, AHEAD)
	if danger then
		told = { yards = danger.from, to = danger.to, level = danger.level, low = danger.low, elite = danger.elite, you = you.level,
			side = Calmer(you, ax, ay, bx, by, here, danger) }
	end
	return told
end
function ns.ForgetDanger() toldFor = nil end

-- In words: the line under the arrow's distance, and the lines of its tooltip.
function ns.DangerWords(danger)
	local yards = math.floor(danger.yards / 10 + 0.5) * 10
	local words = yards < 10 and (danger.elite and L.DANGER_ELITE_HERE or L.DANGER_HERE):format(danger.level)
		or (danger.elite and L.DANGER_ELITE_IN or L.DANGER_IN):format(danger.level, yards)
	return words, danger.side and (danger.side == "left" and L.DANGER_LEFT or L.DANGER_RIGHT) or nil
end
function ns.DangerTip(danger)
	return (danger.low == danger.level and L.DANGER_TIP_ONE:format(danger.level, danger.you)
		or L.DANGER_TIP:format(danger.low, danger.level, danger.you))
end
