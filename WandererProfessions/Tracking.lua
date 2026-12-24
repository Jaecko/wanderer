local ADDON, ns = ...
local L = ns.L

-- The comfort around gathering, on the minimap's tracking (Find Herbs, Find Minerals): a notice when the tracking you
-- had is gone, and, if you asked, the two taking turns for who has both trades. Only the game's own tracking calls
-- (C_Minimap.GetNumTrackingTypes / GetTrackingInfo / SetTracking: no spell is cast, so no global cooldown and nothing
-- protected). Nothing runs while both options are off: no event, no timer.

local W = Wanderer
local U = W and W.Util
local Safe, Clean = U and U.Safe, U and U.Clean

local SPELLS = { [2383] = 1, [2580] = 2 } -- Find Herbs, Find Minerals (1 herb, 2 ore: the kinds of Gather.lua)
local SPELL_IDS = { 2383, 2580 }
local EVERY = { [8] = true, [12] = true, [20] = true, [30] = true }
local DEFAULT_EVERY = 12
local SETTLE = 8 -- (seconds after a login, a trip or a resurrection: the game puts its tracking back by itself)
local OWN_CHANGE = 2 -- (seconds in which a change of tracking is ours, not yours)
local MANUAL_PAUSE = 60 -- (seconds the alternation leaves your own choice alone)
local ZONE_REMINDER_EVERY = 600 -- (a trip: the notice at most this often; a login or a resurrection: always)
local FAILURES = 3 -- (switches the game did not take: the alternation waits a minute)

local events, ticker
local registered = false
local blocked = false -- (the game refused an addon's change: nothing more is tried)
local jobs, jobsAt = { false, false }, -1
local elapsed, expected, failures = 0, nil, 0
local mineUntil, settleUntil, pauseUntil = 0, 0, 0
local toldAt

local function Api(name) return (_G.C_Minimap and _G.C_Minimap[name]) or _G[name] end
local function Now() return GetTime() end

local function SpellName(id)
	local name = U.SpellName(id)
	return type(name) == "string" and name:lower() or nil
end

local function KindOf(spell, name)
	if SPELLS[spell] then return SPELLS[spell] end
	if type(name) ~= "string" then return nil end
	for kind, id in ipairs(SPELL_IDS) do
		if SpellName(id) == name:lower() then return kind end
	end
end

local function Info(index)
	local a, b, c, d, e, f = Safe(Api("GetTrackingInfo"), index)
	if type(a) == "table" then return a.name, a.texture, a.active, nil, nil, a.spellID end
	return a, b, c, d, e, f
end

-- The gathering trackings the game offers: { [kind] = { index, name, icon, active } }; nil when it offers no list.
local function Scan()
	local count = Api("GetNumTrackingTypes") and Clean(Safe(Api("GetNumTrackingTypes")))
	if type(count) ~= "number" or not Api("GetTrackingInfo") then return nil end
	local found = {}
	for index = 1, count do
		local name, icon, active, _, _, spell = Info(index)
		local kind = KindOf(spell, name)
		if kind then found[kind] = { index = index, name = name, icon = icon, active = active and true or false } end
	end
	return found
end

local function ActiveKind(found)
	if not found then return nil end
	if found[1] and found[1].active then return 1 end
	if found[2] and found[2].active then return 2 end
end

-- Your gathering trades (read again at most every half minute): jobs[1] herbs, jobs[2] veins.
local function Jobs()
	local now = Now()
	if jobsAt < 0 or now - jobsAt >= 30 then
		jobsAt = now
		jobs = { false, false }
		for _, job in ipairs(ns.GatherJobs()) do jobs[job.kind] = true end
	end
	return jobs
end

local function Settings() return ns.On() and ns.Settings() or nil end

-- Both trades, and the game able to change a tracking: the alternation is possible.
function ns.TrackingBoth()
	local list = Jobs()
	return list[1] and list[2] and Api("SetTracking") ~= nil and not blocked or false
end

local function Swapping()
	local settings = Settings()
	return settings and settings.trackSwap and ns.TrackingBoth() or false
end

-- One tracking on, by the game's own call (and noted as ours, so that it is not taken for your choice).
local function Switch(found, kind)
	local set, entry = Api("SetTracking"), found and found[kind]
	if not (set and entry) or blocked then return false end
	mineUntil = Now() + OWN_CHANGE
	expected = kind
	return pcall(set, entry.index, true) and true or false
end

-- The alternation waits ---------------------------------------------------------------------------------------

local function Flag(fn, ...) return Clean(Safe(fn, ...)) and true or false end

-- Why the alternation waits now (nothing changes while one of these holds).
local function Waiting()
	if Now() < pauseUntil or Now() < settleUntil then return true end
	if U.IsSkipping() or InCombatLockdown() or Flag(UnitAffectingCombat, "player") then return true end
	if Flag(UnitIsDeadOrGhost, "player") or Flag(UnitOnTaxi, "player") or Flag(UnitInVehicle, "player") then return true end
	if Flag(UnitCastingInfo, "player") or Flag(UnitChannelInfo, "player") or Flag(_G.SpellIsTargeting) then return true end
	if (_G.LootFrame and _G.LootFrame:IsShown()) or Flag(IsResting) then return true end
	if Flag(IsFlying) or Flag(IsStealthed) then return true end
	-- (standing still: nothing to find while you are not walking)
	return (Clean(Safe(GetUnitSpeed, "player")) or 0) == 0
end

local function Tick()
	local settings = Settings()
	if not (settings and settings.trackSwap) or not ns.TrackingBoth() then
		elapsed = 0
		return
	end
	if Waiting() then
		elapsed, expected = 0, nil
		return
	end
	local found = Scan()
	if not (found and found[1] and found[2]) then return end
	local active = ActiveKind(found)
	if expected then
		-- (the last switch: taken, or the game kept the other one, a form or a state that does not allow it)
		failures = active == expected and 0 or failures + 1
		expected = nil
		if failures >= FAILURES then
			failures, pauseUntil = 0, Now() + MANUAL_PAUSE
			return
		end
	end
	local db = ns.DB()
	if active then db.trackHad = active end
	if not active then
		-- (a death took it away: the one you had comes back; one you turned off yourself is not asked back)
		if db.trackHad and found[db.trackHad] then Switch(found, db.trackHad) end
		return
	end
	elapsed = elapsed + 1
	local every = tonumber(settings.trackEvery)
	if elapsed >= (every and EVERY[every] and every or DEFAULT_EVERY) then
		elapsed = 0
		Switch(found, 3 - active)
	end
end

-- The notice --------------------------------------------------------------------------------------------------

-- The tracking you had, when it is gone and the moment is quiet; nil otherwise (a fight, an instance, a taxi, a ghost).
local function Lost()
	local had = ns.DB().trackHad
	if not (had and Jobs()[had]) then return nil end
	if InCombatLockdown() or Flag(UnitIsDeadOrGhost, "player") or Flag(UnitOnTaxi, "player") then return nil end
	if Flag(IsInInstance) then return nil end
	local found = Scan()
	if not found or ActiveKind(found) or not found[had] then return nil end
	return found[had], had, found
end

local function Restore(kind)
	if InCombatLockdown() then return end
	local found = Scan()
	if found and not ActiveKind(found) then Switch(found, kind) end
end

local function Remind(occasion)
	local settings = Settings()
	if not (settings and settings.trackReminder) or Swapping() then return end
	if occasion == "trip" and toldAt and Now() - toldAt < ZONE_REMINDER_EVERY then return end
	-- (one on now: that is the one you have, to be missed later)
	local on = ActiveKind(Scan())
	if on then ns.DB().trackHad = on end
	local entry, kind = Lost()
	if not entry then return end
	toldAt = Now()
	local canSet = Api("SetTracking") ~= nil and not blocked
	W.Toast(L.TRACK_LOST_TITLE, (canSet and L.TRACK_LOST_TEXT or L.TRACK_LOST_TEXT_MENU):format(entry.name or "?"), {
		kicker = W.ModuleName("professions"), icon = entry.icon, tone = "blue", wait = 90, kind = "professionsTracking", kindName = L.TRACK_LOST_TITLE, latest = true,
		onClick = canSet and function() Restore(kind) end or nil, hint = canSet and L.TRACK_LOST_HINT or nil,
		-- (turned back on meanwhile, or the options changed, or a fight: nothing to say any more)
		still = function()
			local now = Settings()
			return now and now.trackReminder and Lost() ~= nil or false
		end,
	})
end

-- (the first occasion asked for wins until the notice is made)
local askedFor
local remindLater = U.Debounce(SETTLE - 1, function()
	local occasion = askedFor
	askedFor = nil
	Remind(occasion)
end)
local function RemindSoon(occasion)
	askedFor = askedFor or occasion
	remindLater()
end

-- The events --------------------------------------------------------------------------------------------------

local function OnTracking()
	local now = Now()
	local active = ActiveKind(Scan())
	if active then ns.DB().trackHad = active end
	-- (ours, a resurrection putting it back or taking it, a ghost: not your choice)
	if now < mineUntil or now < settleUntil or Flag(UnitIsDeadOrGhost, "player") then return end
	-- (yours: kept until you change it again; turned off by you, it is not asked back)
	if Swapping() then pauseUntil, elapsed = now + MANUAL_PAUSE, 0 end
	if not active then ns.DB().trackHad = nil end
end

-- The change of tracking the game refused, by its name; an unnamed one only just after one of ours (this addon asks other
-- things of the game: forgetting a profession, a craft).
local function RefusedTracking(action)
	if type(action) == "string" and action:find("SetTracking", 1, true) then return true end
	return Now() < mineUntil and (type(action) ~= "string" or action:find("UNKNOWN", 1, true) ~= nil)
end

local function OnEvent(_, event, arg1, arg2)
	if event == "MINIMAP_UPDATE_TRACKING" then return OnTracking() end
	if event == "ADDON_ACTION_FORBIDDEN" or event == "ADDON_ACTION_BLOCKED" then
		if arg1 == ADDON and not blocked and RefusedTracking(arg2) then
			blocked = true
			W.Print(L.TRACK_BLOCKED)
		end
		return
	end
	settleUntil = Now() + SETTLE
	jobsAt = -1
	if event == "PLAYER_ENTERING_WORLD" then
		if arg1 or arg2 then return RemindSoon("login") end
		return RemindSoon("trip")
	end
	if event == "ZONE_CHANGED_NEW_AREA" then return RemindSoon("trip") end
	RemindSoon("back") -- (PLAYER_ALIVE, PLAYER_UNGHOST)
end

local EVENTS = { "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "PLAYER_ALIVE", "PLAYER_UNGHOST", "MINIMAP_UPDATE_TRACKING",
	"ADDON_ACTION_FORBIDDEN", "ADDON_ACTION_BLOCKED" }

-- The options changed (or the character): the events and the timer for what is on, none for what is off.
function ns.TrackingChanged()
	local settings = Settings()
	local reminder, swap = settings and settings.trackReminder, settings and settings.trackSwap
	if reminder or swap then
		if not registered then
			events = events or CreateFrame("Frame")
			events:SetScript("OnEvent", OnEvent)
			for _, event in ipairs(EVENTS) do pcall(events.RegisterEvent, events, event) end
			registered = true
		end
	elseif registered then
		events:UnregisterAllEvents()
		registered = false
	end
	if swap and not ticker and C_Timer and C_Timer.NewTicker then
		jobsAt, elapsed, failures, expected = -1, 0, 0, nil
		ticker = C_Timer.NewTicker(1, Tick)
	elseif not swap and ticker then
		ticker:Cancel()
		ticker, elapsed, expected = nil, 0, nil
	end
end

function ns.InitTracking()
	ns.OnChanged(ns.TrackingChanged)
	ns.TrackingChanged()
	-- (a session that begins with the character already in the world)
	if registered and IsLoggedIn and IsLoggedIn() then
		settleUntil = Now() + SETTLE
		RemindSoon("login")
	end
end

-- /wprofessions tracking: what the game says of the tracking, to check on a new client.
function ns.TrackingDump()
	local found = Scan()
	local lines = { ("tracking: %s, set %s, list %s"):format(Api("GetTrackingInfo") and "info" or "no info",
		Api("SetTracking") and "yes" or "no", found and "read" or "none") }
	for kind, entry in pairs(found or {}) do
		lines[#lines + 1] = ("kind %d: %s (index %d) %s"):format(kind, tostring(entry.name), entry.index, entry.active and "on" or "off")
	end
	lines[#lines + 1] = ("had %s, blocked %s, swapping %s"):format(tostring(ns.DB().trackHad), tostring(blocked), tostring(Swapping()))
	return lines
end
