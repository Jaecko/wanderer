local _, ns = ...

-- Another player's statistics (their gold, their quests, their deaths...) read through the game's comparison of
-- achievements: SetAchievementComparisonUnit, its answer INSPECT_ACHIEVEMENT_READY, GetComparisonStatistic, then the
-- comparison cleared. One asked at a time, never in a fight, within reach, a few seconds apart, given up after 15
-- seconds; the game's own comparison (its achievements window comparing someone) always first: never taken from it.
-- Nothing is kept: the answer goes to the one who asked. Also a player's talents branch by branch (yourself, or the
-- player the game inspected last) and money written by the game read back in copper.

local U = ns.Util
local Safe, Clean = U.Safe, U.Clean

local GAP = 2 -- seconds between two questions
local GIVE_UP = 15 -- seconds without an answer: given up
local BRANCHES = 3
local KEYS_MOST = 3 -- the talents named in a branch

-- (a game function this client may lack: nil then)
local function API(name) return rawget(_G, name) end

local asking -- { guid, ids, done }
local lastAt = -1000
local listener

-- Whether this client lends another player's statistics at all.
function ns.CompareStatsOn()
	return API("SetAchievementComparisonUnit") ~= nil and API("GetComparisonStatistic") ~= nil
end

-- The game's achievements window comparing someone: that comparison is the game's.
local function GameComparing()
	local frame = rawget(_G, "AchievementFrameComparison")
	return frame ~= nil and Clean(Safe(frame.IsShown, frame)) and true or false
end

local function Clear()
	if not GameComparing() then Safe(API("ClearAchievementComparisonUnit")) end
end

local function Finish(values, why, points)
	local was = asking
	asking = nil
	if listener then pcall(listener.UnregisterEvent, listener, "INSPECT_ACHIEVEMENT_READY") end
	if was then pcall(was.done, values, why, points) end
end

local function OnEvent(_, _, guid)
	if not (asking and Clean(guid) and guid == asking.guid) then return end
	local values = {}
	for _, id in ipairs(asking.ids) do values[id] = Clean(Safe(API("GetComparisonStatistic"), id)) end
	local points = Clean(Safe(API("GetComparisonAchievementPoints")))
	Clear()
	Finish(values, nil, type(points) == "number" and points or nil)
end

-- unit's statistics by their ids: done(values { id -> the game's text: a number, money with its coins, "--" }, why,
-- points (their achievement points, when told)). values nil, why: "unavailable" (not in this client), "fight", "gone"
-- (not a player the game sees), "self", "game" (the game's window compares), "busy" (another question waits), "far",
-- "timeout". Asked again a moment later when the last question is too recent.
function ns.CompareStats(unit, ids, done)
	if type(done) ~= "function" or type(ids) ~= "table" then return end
	if not ns.CompareStatsOn() then return done(nil, "unavailable") end
	if InCombatLockdown() then return done(nil, "fight") end
	local guid = unit and Clean(Safe(UnitGUID, unit))
	if not (guid and Clean(Safe(UnitIsPlayer, unit))) then return done(nil, "gone") end
	if Clean(Safe(UnitIsUnit, unit, "player")) then return done(nil, "self") end
	if GameComparing() then return done(nil, "game") end
	if asking then return done(nil, "busy") end
	if not ns.Inspect.InReach(unit) or (CanInspect and not Clean(Safe(CanInspect, unit))) then return done(nil, "far") end
	local wait = lastAt + GAP - GetTime()
	if wait > 0 then
		C_Timer.After(wait, function()
			-- (the same player still there: asked; else told gone)
			if Clean(Safe(UnitGUID, unit)) == guid then ns.CompareStats(unit, ids, done) else done(nil, "gone") end
		end)
		return
	end
	local mine = { guid = guid, ids = ids, done = done }
	asking, lastAt = mine, GetTime()
	if not listener then
		listener = CreateFrame("Frame")
		listener:SetScript("OnEvent", OnEvent)
	end
	pcall(listener.RegisterEvent, listener, "INSPECT_ACHIEVEMENT_READY")
	if not pcall(API("SetAchievementComparisonUnit"), unit) then return Finish(nil, "unavailable") end
	C_Timer.After(GIVE_UP, function()
		if asking ~= mine then return end
		Clear()
		Finish(nil, "timeout")
	end)
end

-- Money as the game writes a statistic ("12[gold] 34[silver] 5[copper]", its coins as pictures) in copper; nil when
-- the text is anything else (a count, "--", words): shown as it is then.
local COINS = { gold = 10000, silver = 100, copper = 1 }
function ns.StatCopper(text)
	if type(text) ~= "string" or not text:find("|[TA]") then return nil end
	local total, found = 0, false
	local function Coin(digits, coin)
		local value = COINS[coin:lower()]
		digits = digits:gsub("[^%d]", "")
		if value and digits ~= "" then
			total, found = total + tonumber(digits) * value, true
			return ""
		end
	end
	local rest = text:gsub("(%d[%d%s,%.]*)%s*|T[^|]-UI%-(%a+)Icon[^|]*|t", Coin)
	rest = rest:gsub("(%d[%d%s,%.]*)%s*|A:[^|]-coin%-(%a+)[^|]*|a", Coin)
	if not found or rest:find("%S") then return nil end
	return total
end

-- A player's talents branch by branch: { { name, points, keys = { the deepest talents taken, by name } } x3 }; nil
-- when nothing is known. Yourself read live; another player from the game's last inspection (INSPECT_READY told).
function ns.UnitTalents(unit)
	local inspect = ns.Inspect
	if not (unit and inspect and inspect.Tree) then return nil end
	local config
	if Clean(Safe(UnitIsUnit, unit, "player")) then
		config = C_ClassTalents and Clean(Safe(C_ClassTalents.GetActiveConfigID))
	else
		-- (the game's last inspection must be this player's)
		if inspect.LastIsOf and not inspect.LastIsOf(unit) then return nil end
		config = Constants and Constants.TraitConsts and Constants.TraitConsts.INSPECT_TRAIT_CONFIG_ID
	end
	local nodes = config and inspect.Tree(config)
	if not nodes then return nil end
	local names = inspect.BranchNames(unit)
	local branches, total = {}, 0
	for index = 1, BRANCHES do branches[index] = { name = names[index] or tostring(index), points = 0, keys = {}, taken = {} } end
	for _, node in ipairs(nodes) do
		local branch = branches[node.branch]
		if branch and node.ranks > 0 then
			branch.points, total = branch.points + node.ranks, total + node.ranks
			branch.taken[#branch.taken + 1] = node
		end
	end
	if total == 0 then return nil end
	for _, branch in ipairs(branches) do
		table.sort(branch.taken, function(a, b)
			if a.tier ~= b.tier then return a.tier > b.tier end
			return a.column < b.column
		end)
		for _, node in ipairs(branch.taken) do
			local name = node.spell and U.SpellName(node.spell)
			if name and #branch.keys < KEYS_MOST then branch.keys[#branch.keys + 1] = name end
		end
		branch.taken = nil
	end
	return branches
end
