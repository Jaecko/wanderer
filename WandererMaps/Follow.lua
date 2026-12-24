local _, ns = ...
local L = ns.L

-- Following a companion: the arrow points to one of your group for as long as the game gives his place (the
-- zone you are on, or the maps around it), with the distance, never "reached". It goes when he leaves the group
-- or you let him go; the route followed waits underneath and goes on after. For this session only.

local W = Wanderer
local U = W and W.Util
local Safe, Clean = U and U.Safe, U and U.Clean

local ROWS_MOST = 4 -- companions offered on the arrow's card (a raid: the others said, their marks one click away)

local following -- { guid, name }
local cached -- the unit he was last found on (units shift when the group changes: checked by guid)

local function Guid(unit) return Clean(Safe(UnitGUID, unit)) end

-- His unit now (nil: no longer in the group).
local function FollowUnit()
	if not following then return nil end
	if cached and Guid(cached) == following.guid then return cached end
	cached = nil
	for _, unit in ipairs(ns.GroupUnits()) do
		if Guid(unit) == following.guid then
			cached = unit
			return unit
		end
	end
	return nil
end

-- Where a unit stands: map, x, y on the zone you are on, else on the maps around it (nil: the game gives none, a
-- secret one included; nothing is guessed).
function ns.MemberPlace(unit)
	local map = C_Map and Clean(Safe(C_Map.GetBestMapForUnit, "player"))
	for _ = 1, 4 do
		if not map or map == 0 then return nil end
		local point = Safe(C_Map.GetPlayerMapPosition, map, unit)
		if type(point) == "table" and not U.IsSecret(point) then
			local x, y = Safe(point.GetXY, point)
			x, y = Clean(x), Clean(y)
			if x and y and not (x == 0 and y == 0) then return map, x, y end
		end
		map = select(2, U.MapKind(map))
	end
	return nil
end

function ns.FollowStop(quiet)
	if not following then return false end
	local name = following.name
	following, cached = nil, nil
	if not quiet then W.Print(L.FOLLOW_GONE:format(name)) end
	ns.Changed()
	return true
end

-- He is followed (a unit of your group): true when it could be.
function ns.FollowStart(unit)
	local guid, name = Guid(unit), Clean(Safe(UnitName, unit))
	if not (guid and name) then return false end
	following, cached = { guid = guid, name = name }, unit
	ns.Changed()
	return true
end

function ns.FollowedName() return following and following.name or nil end

-- The point the arrow follows for him (nil: nobody followed); gone from the group, he is let go and said.
function ns.FollowedMember()
	if not following then return nil end
	local unit = FollowUnit()
	if not unit then
		ns.FollowStop()
		return nil
	end
	local map, x, y = ns.MemberPlace(unit)
	-- (no place: the arrow says "elsewhere"; reach 0, he is never reached)
	return { title = following.name, map = map, x = x, y = y, member = true, reach = 0 }
end

-- The choices of a card: stop following him, follow one of the group (a card's rows, the arrow's and the atlas').
local function Row(text, run) return { text = text, glyph = "chevron", run = run } end
function ns.FollowRows(only)
	local rows, count = {}, 0
	local onlyGuid = only and Guid(only)
	if following and (not only or onlyGuid == following.guid) then
		rows[1] = Row(L.FOLLOW_STOP:format(following.name), function() ns.FollowStop(true) end)
	end
	for _, unit in ipairs(only and { only } or ns.GroupUnits()) do
		local name = Clean(Safe(UnitName, unit))
		if name and not (following and Guid(unit) == following.guid) then
			count = count + 1
			if count <= ROWS_MOST then rows[#rows + 1] = Row(L.FOLLOW:format(name), function() ns.FollowStart(unit) end) end
		end
	end
	if count > ROWS_MOST then
		rows[#rows + 1] = Row(L.FOLLOW_MORE:format(count - ROWS_MOST), function() ns.AtlasShow() end)
	end
	return rows
end

-- A mark of the atlas clicked: his card.
function ns.FollowCard(owner, unit)
	local name = Clean(Safe(UnitName, unit))
	if not name then return nil end
	local rows = ns.FollowRows(unit)
	if not rows[1] then return nil end
	return W.Skin.ActionCard(owner, { title = name, atCursor = true, width = 260, rows = rows })
end
