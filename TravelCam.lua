local _, ns = ...

-- Cinematic view on a flight, asked for that flight by its camera button (travel.cinemaButton shows it; every flight
-- starts with the usual camera): the camera glides slowly from one view to the next, to take in the old world (never
-- a cut, never from the front, from above or close). Five views, drawn without the same one twice in a row, each held
-- 10 to 14 seconds after a glide of 4 to 14:
--   vista (the land beside, near the horizon), far (the rider small in the sky, at the game's farthest), orbit (a slow
--   turn around the rider), follow (behind, from afar), reveal (stepping back slowly). The sides change most of the
--   time, the glide from one to the other always round the back. A new zone entered: an arrival, far behind, the zone
--   opening ahead.
--
-- Only the camera's own moves are used: the yaw by small exact cuts every frame (FlipCameraYaw, counted: the game gives
-- no reading of it), the distance by CameraZoomIn/Out (they add up on the destination, so the distance wanted is
-- followed from the one sent, never a reading taken while the camera moves); the tilt is never touched.
--
-- Home before the landing (the flight's seconds left, from Wanderer Maps): the camera glides back to where it stood
-- when the view began. The view also ends, everything put back (the turns undone, the distance given back), at the
-- landing (seen by the view itself too), in a fight, a conversation, by its button or its setting. When you turn or
-- zoom the camera yourself it stops at once and leaves it to you; its own turns are undone at the landing.
-- What it does is told in WandererDB.cinemaTrace (the last 150 lines), to be read outside the game.

local U = ns.Util
local Safe, Clean = U.Safe, U.Clean

local SHOT_MIN, SHOT_MAX = 10, 14 -- seconds a shot lasts, once the camera has glided to it
local GLIDE = 8 -- degrees a second at most while the camera glides from one shot to the next (never a cut)
local GLIDE_MIN, GLIDE_MAX = 4, 14 -- seconds a glide takes (a change of side, round the back, the longest)
local SWITCH = 0.7 -- the chance a view is taken on the other side
local TICK = 0.25 -- seconds between two looks (the distance moves in small steps)
local ZOOM_MIN, ZOOM_MAX = 2, 39 -- yards: the distances asked stay in (the game keeps its own farthest)
local FIRST = 0.1 -- seconds from the button to the first view

-- A shot: where the camera goes from behind the mount (yaw in degrees, right positive; zoom in yards), then how it
-- drifts, slowly (degrees or yards a second). mirror: either side.
local SHOTS = {
	{ name = "vista", yaw = 95, zoom = 18, yawDrift = 0.6, mirror = true }, -- the land beside, near the horizon
	{ name = "far", yaw = 20, zoom = 39, zoomDrift = 0.15, mirror = true }, -- the rider small in the sky
	{ name = "orbit", yaw = 35, zoom = 15, yawDrift = 3.5, mirror = true }, -- a slow turn around the rider
	{ name = "follow", yaw = 0, zoom = 17, yawDrift = 0.5, mirror = true }, -- behind, from afar
	{ name = "reveal", yaw = 50, zoom = 12, zoomDrift = 0.8, mirror = true }, -- stepping back, the land showing
}
local ARRIVAL = { name = "arrival", yaw = 0, zoom = 39, zoomDrift = 0.1 } -- far behind, the new zone ahead

local yawAxis
local flight = false -- a flight is followed (the shots running, or left to the player)
local running = false -- the shots go on
local token = 0 -- the shots' own: a late timer of shots ended (the player's hand, the end) does nothing
local flightId = 0 -- the flight's own (the landing watched even after the player's hand)
local ours = false -- (a move asked by Wanderer, not by the player)
local last -- the shot before
local lastSide = 1
local shotStarted, shotEnds, shotNumber = 0, 0, 0
local base, dest -- the distance at the start, and where Wanderer sent the camera
local given -- what the end gave back (the travel mode asks after the view saw the landing itself)
local zoomRate, zoomOwed = 0, 0 -- the shot's drift of distance, and what is not yet sent
local zoomTarget -- while gliding: the distance the glide goes to (the rate stops there)
-- The yaw turned in small exact cuts, every frame (the game's turning moves are timed, their stop always a little late:
-- counted, they drift, and the landing would not find the camera where it was). yawLeft: degrees of a glide still to
-- turn (nil while drifting); yawRate: degrees a second, signed.
local yawLeft, yawRate = nil, 0
local yawDriver
-- Home before the landing: the flight's seconds left (Wanderer Maps follows the flight) bring the camera back to where
-- it stood when the view began, gliding, before the landing; the landing then finds it home.
local HOME_BEFORE, HOME_GUESSED = 15, 25 -- seconds before the landing, the time learned or guessed
local homing = false
-- Two of the game's camera settings borrowed for the view only, the player's own given back once the camera came home
-- (kept through a /reload or a crash, put back at the next login): the farthest the camera may go raised (the far
-- shot: the rider small in the sky), and the game's own turning of the camera behind a moving character stopped (it
-- would turn the camera on its own, unseen by Wanderer: the camera would not come home where it left).
local BORROWED = { cameraDistanceMaxZoomFactor = "2.6", cameraSmoothStyle = "0" }
local REACH_BACK = 3
local function Reach(on)
	local kept = ns.Kept("cinemaReach")
	if type(kept) == "string" then kept = { cameraDistanceMaxZoomFactor = kept } end
	if on then
		if kept ~= nil then return end
		kept = {}
		for name, value in pairs(BORROWED) do
			local now = Clean(Safe(GetCVar, name))
			local raise = name ~= "cameraDistanceMaxZoomFactor" or (tonumber(now) and tonumber(now) < tonumber(value))
			if now ~= nil and tostring(now) ~= value and raise then
				kept[name] = tostring(now)
				Safe(SetCVar, name, value)
			end
		end
		ns.Keep("cinemaReach", kept)
		return
	end
	if kept == nil then return end
	ns.Keep("cinemaReach", nil)
	for name, value in pairs(kept) do Safe(SetCVar, name, value) end
end

local function Trace(text, ...)
	if type(WandererDB) ~= "table" then return end
	local trace = WandererDB.cinemaTrace
	if type(trace) ~= "table" then trace = {} WandererDB.cinemaTrace = trace end
	local ok, line = pcall(string.format, text, ...)
	trace[#trace + 1] = string.format("%s %.1f %s", date and date("%H:%M:%S") or "", GetTime(), ok and line or text)
	while #trace > 150 do table.remove(trace, 1) end
end
ns.CinemaTrace = Trace

-- (asked by its button for this flight only: every take-off starts with the usual camera)
local wanted = false
local function On()
	return wanted and ns.db and ns.db.enabled and ns.db.travel.enabled and true or false
end

-- Wanderer's own move: the hooks watching the player's hand let it pass.
local function Mine(fn, ...)
	ours = true
	local ok = pcall(fn, ...)
	ours = false
	return ok
end

local function Axes()
	if not yawAxis then yawAxis = ns.CameraAxis("yaw") end
end

-- The way round to an angle, from where the camera is: -180 to 180.
local function Shortest(degrees) return (degrees + 180) % 360 - 180 end

-- The farthest the game lets the camera go (its own setting, read only): 15 yards times its factor. Past it, a distance
-- counted would be wrong and every step closer after it too close.
local function Farthest()
	local factor = tonumber(Clean(Safe(GetCVar, "cameraDistanceMaxZoomFactor")))
	return math.min(ZOOM_MAX, 15 * (factor or 1.9))
end

-- The distance sent to a value (from the one sent before): CameraZoomIn/Out add up on the destination.
local function ZoomTo(distance, free)
	if not free then distance = math.max(ZOOM_MIN, math.min(Farthest(), distance)) end
	if not dest then return distance end
	local delta = distance - dest
	if math.abs(delta) < 0.05 then return distance end
	if delta > 0 and CameraZoomOut then
		Mine(CameraZoomOut, delta)
		dest = distance
	elseif delta < 0 and CameraZoomIn then
		Mine(CameraZoomIn, -delta)
		dest = distance
	end
	return distance
end

local function StopMoves()
	yawAxis.Stop()
	zoomRate, zoomOwed, zoomTarget = 0, 0, nil
	yawLeft, yawRate = nil, 0
	if yawDriver then yawDriver:Hide() end
end

local function YawStep(_, elapsed)
	if not (flight and running) or yawRate == 0 then return yawDriver:Hide() end
	local step = yawRate * elapsed
	if yawLeft then
		if math.abs(step) >= math.abs(yawLeft) then step = yawLeft end
		yawLeft = yawLeft - step
	end
	if math.abs(step) > 0 then Mine(function() yawAxis.Cut(step > 0 and 1 or -1, math.abs(step)) end) end
	if yawLeft and math.abs(yawLeft) < 0.01 then yawLeft, yawRate = nil, 0 end
end
local function YawTurn(rate, degrees)
	if not yawDriver then
		yawDriver = CreateFrame("Frame")
		yawDriver:SetScript("OnUpdate", YawStep)
	end
	yawRate, yawLeft = rate, degrees
	yawDriver:SetShown(rate ~= 0)
end

-- The yaw and the distance glide to a shot, together, slowly; the seconds it takes.
local function Glide(yaw, zoom)
	-- (straight from where the camera is, never the short way round the front: every view stands behind or beside)
	local turn = yaw - yawAxis.Total()
	local seconds = math.max(GLIDE_MIN, math.min(GLIDE_MAX, math.abs(turn) / GLIDE))
	if math.abs(turn) >= 0.05 then YawTurn(turn / seconds, turn) end
	zoom = math.max(ZOOM_MIN, math.min(Farthest(), zoom))
	if dest then zoomTarget, zoomRate = zoom, (zoom - dest) / seconds end
	return seconds
end

-- The yaw back to where it was when the view began (the turns counted, one exact cut); the degrees undone.
local function Undo()
	StopMoves()
	local yaw = yawAxis.Total()
	local turn = Shortest(-yaw)
	if math.abs(turn) >= 0.01 then Mine(function() yawAxis.Cut(turn > 0 and 1 or -1, math.abs(turn)) end) end
	return yaw
end

local function NextShot(forced)
	local shot = forced
	if not shot then
		local pool = {}
		for _, one in ipairs(SHOTS) do
			if one.name ~= last then pool[#pool + 1] = one end
		end
		shot = pool[math.random(#pool)]
	end
	last = shot.name
	shotNumber = shotNumber + 1
	shotStarted = GetTime()
	-- (the other side most of the time: views that vary)
	local side = 1
	if shot.mirror then
		side = math.random() < SWITCH and -lastSide or lastSide
		lastSide = side
	end
	local length = SHOT_MIN + math.random() * (SHOT_MAX - SHOT_MIN)
	local yaw = shot.yaw * side
	StopMoves()
	local wait = Glide(yaw, shot.zoom)
	shotEnds = GetTime() + wait + length
	Trace("shot %d %s: yaw %.0f zoom %.1f, drift yaw %.1f zoom %.1f per second, %.1f seconds", shotNumber, shot.name, yaw,
		shot.zoom, (shot.yawDrift or 0) * side, zoomRate, length)
	-- The drift starts once the glide is over (unless another view came meanwhile, or the camera went home).
	local mine, this = token, shotNumber
	C_Timer.After(wait + 0.05, function()
		if mine ~= token or this ~= shotNumber or homing or not running then return end
		zoomTarget, zoomRate = nil, shot.zoomDrift or 0
		YawTurn(side * (shot.yawDrift or 0))
	end)
end

-- The end: moves stopped, the turns undone, the distance given back (returned: where the camera was sent, for the
-- travel mode to bring it to yours; nil when the distance is the player's).
local function Finish(reason, handed)
	if not flight then return end
	flight, running = false, false
	token = token + 1
	-- (the farthest given back once the camera came back near: at once on a logout)
	if reason == "reload" then Reach(false)
	else
		local mine = flightId
		C_Timer.After(REACH_BACK, function() if mine == flightId and not flight then Reach(false) end end)
	end
	Axes()
	local yaw = Undo()
	local zoom = dest
	if handed then
		zoom = nil -- (the distance is the player's)
	elseif zoom and base then
		ZoomTo(base, true)
		zoom = base
	end
	Trace("end (%s): yaw %.0f undone, distance %s", reason, yaw, zoom and string.format("%.1f", zoom) or "yours")
	dest = nil
	given = zoom
	return zoom
end

-- The player's hand on the camera: it stops, and what it did waits for the landing (still watched).
local function Taken(what)
	if not running then return end
	running = false
	token = token + 1
	Axes()
	StopMoves()
	Trace("stopped: the camera is yours (%s)", tostring(what))
end

-- The camera home: gliding back to where it stood when the view began, its distance too; no more views this flight.
function ns.TravelCamHome(why)
	if not (flight and running) or homing then return end
	homing = true
	StopMoves()
	local turn = -yawAxis.Total()
	local seconds = math.max(GLIDE_MIN, math.min(GLIDE_MAX, math.abs(turn) / GLIDE))
	if math.abs(turn) >= 0.05 then YawTurn(turn / seconds, turn) end
	if dest and base then zoomTarget, zoomRate = base, (base - dest) / seconds end
	Trace("home (%s): yaw %.0f back over %.1f seconds, distance %s", tostring(why), turn, seconds, base and string.format("%.1f", base) or "?")
end

local function Tick(mine)
	if mine ~= token or not flight or not running then return end
	local reason
	if not On() then reason = "setting off"
	elseif InCombatLockdown() or ns.inCombat then reason = "fight"
	elseif ns.sceneActive then reason = "conversation" end
	if reason then return Finish(reason) end
	if zoomRate ~= 0 and dest then
		zoomOwed = zoomOwed + zoomRate * TICK
		-- (a glide stops at its distance)
		if zoomTarget and ((zoomRate > 0 and dest + zoomOwed >= zoomTarget) or (zoomRate < 0 and dest + zoomOwed <= zoomTarget)) then
			zoomOwed, zoomRate = zoomTarget - dest, 0
		end
		if math.abs(zoomOwed) >= 0.2 or (zoomRate == 0 and zoomOwed ~= 0) then
			ZoomTo(dest + zoomOwed)
			zoomOwed = 0
		end
	end
	if not homing then
		local maps = rawget(_G, "WandererMaps")
		local left, guessed
		if type(maps) == "table" and maps.FlightLeft then left, guessed = maps.FlightLeft() end
		if type(left) == "number" and left <= (guessed and HOME_GUESSED or HOME_BEFORE) then
			ns.TravelCamHome(string.format("%.0f seconds left", left))
		elseif GetTime() >= shotEnds then
			NextShot()
		end
	end
	C_Timer.After(TICK, function() Tick(mine) end)
end

-- The view started (true), or not: not on a taxi, in a fight, in a conversation, no camera moves.
local function Begin()
	if flight or not On() or not (Clean(Safe(UnitOnTaxi, "player"))) then return false end
	if InCombatLockdown() or ns.sceneActive then return false end
	if not (ns.CameraAxis and CameraZoomIn and CameraZoomOut) then
		Trace("no camera moves: nothing started")
		return false
	end
	Axes()
	StopMoves()
	yawAxis.Reset()
	flight, running, last, homing, given = true, true, nil, false, nil
	shotNumber = 0
	token, flightId = token + 1, flightId + 1
	Reach(true)
	base = Clean(Safe(GetCameraZoom))
	-- (counted from the game's farthest, never past it)
	if base then base = math.min(base, Farthest()) end
	dest = base
	Trace("start: distance %s (turn %s)", base and string.format("%.1f", base) or "?",
		type(rawget(_G, "FlipCameraYaw")) == "function" and "exact" or "timed")
	shotEnds = GetTime() + FIRST
	local mine, id = token, flightId
	-- (the landing seen by the view itself, even when the travel mode did not see the flight start: a /reload in it;
	-- watched after the player's hand too)
	local function Landed()
		if id ~= flightId or not flight then return end
		if not Clean(Safe(UnitOnTaxi, "player")) then return Finish("landing", not running) end
		C_Timer.After(0.5, Landed)
	end
	C_Timer.After(0.5, Landed)
	C_Timer.After(FIRST, function()
		if mine ~= token or not running then return end
		NextShot()
		C_Timer.After(TICK, function() Tick(mine) end)
	end)
	return true
end

local ShowButton
-- Called by the travel mode once the flight is on: the usual camera, the button shown to ask for the view.
function ns.TravelCamStart()
	wanted = false
	if ShowButton then ShowButton() end
end

-- The view asked or put away by its button, for this flight (true: on, false: off, nil: the other one).
function ns.TravelCamToggle(on)
	if on == nil then on = not wanted end
	wanted = on and true or false
	Trace("button: %s", wanted and "on" or "off")
	if wanted then
		-- (not started: the button stays as it was, never gold over nothing)
		if not Begin() then wanted = false end
	elseif flight then
		Finish("button off")
	end
	if ShowButton then ShowButton() end
end

-- The flight ends (or something calls for the camera): everything put back; where the camera was sent is returned
-- (also when the view saw the landing first, given once).
function ns.TravelCamStop(reason)
	wanted = false
	if ShowButton then ShowButton() end
	if not flight then
		local back = given
		given = nil
		return back
	end
	given = nil
	local back = Finish(reason or "stopped", not running)
	given = nil
	return back
end

-- The button: a small camera alone on the screen during a flight (the interface faded, it stays), dim when the view
-- is off, gold when on; a click starts the view or stops it, for this flight. Placeable like the travel card. Its own
-- setting (travel.cinemaButton, on) hides it.
local holder, button
local function ButtonWanted()
	return ns.db and ns.db.enabled and ns.db.travel.enabled and ns.db.travel.cinemaButton ~= false and not InCombatLockdown()
		and Clean(Safe(UnitOnTaxi, "player")) and true or false
end
function ShowButton()
	if not button then return end
	local on = On()
	button.role = on and "gold" or "label"
	button:Tint(button.role)
	holder:SetAlpha(on and 0.85 or 0.5)
	holder:SetShown(ButtonWanted())
end
-- (the mouse on the button: the travel mode keeps the interface away, Curtain.lua)
function ns.TravelCamButtonHovered()
	return holder ~= nil and holder:IsShown() and U.IsMouseOver(holder) and true or false
end
local function ButtonLines()
	local L = ns.L
	return { L.TRAVEL_CINEMA, ns.Skin.Colorize(On() and L.TRAVEL_CINEMA_ON or L.TRAVEL_CINEMA_OFF, On() and "good" or "muted"),
		L.TRAVEL_CINEMA_CLICK }
end
local function MakeButton()
	holder = CreateFrame("Frame", "WandererTravelCinema", UIParent)
	holder:SetSize(28, 28)
	holder:SetFrameStrata("HIGH")
	-- (the travel mode fades the interface: this one stays, as Wanderer's windows do)
	if holder.SetIgnoreParentAlpha then holder:SetIgnoreParentAlpha(true) end
	holder:Hide()
	ns.Placeable({ key = "travelCinema", label = function() return ns.L.PLACING_TRAVEL_CINEMA end, frame = holder, size = { 28, 28 },
		default = { "BOTTOMRIGHT", "BOTTOMRIGHT", -40, 40 },
		enabled = function() return ns.db and ns.db.enabled and ns.db.travel.enabled and true or false end })
	if not ns.PlaceApply("travelCinema", holder) then holder:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", -40, 40) end
	button = ns.Skin.GlyphButton(holder, "camera", 18, ButtonLines, function(self)
		ns.TravelCamToggle()
		if self:IsMouseOver() then ns.Skin.ShowTip(self, ButtonLines()) end
	end)
	button:SetAllPoints(holder)
	button:HookScript("OnEnter", function() holder:SetAlpha(1) end)
	button:HookScript("OnLeave", function() ShowButton() end)
	if ns.Skin.PadLone then ns.Skin.PadLone(button) end
	local events = CreateFrame("Frame")
	for _, event in ipairs({ "PLAYER_CONTROL_LOST", "PLAYER_CONTROL_GAINED", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
		"PLAYER_ENTERING_WORLD" }) do
		events:RegisterEvent(event)
	end
	-- (the taxi is known a moment after the control is lost)
	events:SetScript("OnEvent", function()
		ShowButton()
		C_Timer.After(1.5, ShowButton)
	end)
end

-- (a setting changed: the button shown or not; the travel mode off ends the view)
function ns.RefreshTravelCam()
	if flight and (not On() or ns.db.travel.cinemaButton == false) then Finish("setting off") end
	ShowButton()
end

function ns.InitTravelCam()
	MakeButton()
	-- (a view cut short by a crash: the player's farthest back)
	Reach(false)
	-- A move started before a /reload: stopped (the pitch; Away stops the yaw).
	Safe(MoveViewUpStop)
	Safe(MoveViewDownStop)
	-- The player's hand: the wheel, a dragged click, the keys of the view. Wanderer's own calls are let through.
	-- A click on the world alone is no hand on the camera (the game calls the same function for any click, a target, a
	-- look around): only a click held and dragged, the game then looking with the mouse, is.
	if hooksecurefunc then
		local held = 0
		local function Watch(name)
			held = held + 1
			local mine, checks = held, 0
			local function Look()
				if mine ~= held or not (flight and running) then return end
				if Clean(Safe(IsMouselooking)) then return Taken(name) end
				checks = checks + 1
				if checks < 50 then C_Timer.After(0.1, Look) end
			end
			Look()
		end
		for _, name in ipairs({ "CameraOrSelectOrMoveStart", "TurnOrActionStart" }) do
			if type(_G[name]) == "function" then
				hooksecurefunc(name, function() if flight and running and not ours then Watch(name) end end)
			end
		end
		for _, name in ipairs({ "CameraOrSelectOrMoveStop", "TurnOrActionStop" }) do
			if type(_G[name]) == "function" then hooksecurefunc(name, function() held = held + 1 end) end
		end
		for _, name in ipairs({ "CameraZoomIn", "CameraZoomOut",
			"MoveViewLeftStart", "MoveViewRightStart", "MoveViewUpStart", "MoveViewDownStart", "MoveViewInStart",
			"MoveViewOutStart", "ResetView", "SetView", "NextView", "PrevView" }) do
			if type(_G[name]) == "function" then
				hooksecurefunc(name, function() if flight and running and not ours then Taken(name) end end)
			end
		end
	end
	local events = CreateFrame("Frame")
	for _, event in ipairs({ "PLAYER_REGEN_DISABLED", "GOSSIP_SHOW", "QUEST_GREETING", "QUEST_DETAIL", "PLAYER_LOGOUT" }) do
		events:RegisterEvent(event)
	end
	-- (a new zone entered while the view goes on: the arrival)
	local zones = CreateFrame("Frame")
	zones:RegisterEvent("ZONE_CHANGED_NEW_AREA")
	zones:SetScript("OnEvent", function()
		if not (flight and running) or last == "arrival" or GetTime() - shotStarted < 3 then return end
		Trace("a new zone: %s", tostring(Clean(Safe(GetZoneText)) or "?"))
		NextShot(ARRIVAL)
	end)
	events:SetScript("OnEvent", function(_, event)
		if not flight then return end
		Finish(event == "PLAYER_REGEN_DISABLED" and "fight" or event == "PLAYER_LOGOUT" and "reload"
			or "conversation", not running)
	end)
end
