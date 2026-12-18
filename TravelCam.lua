local _, ns = ...

-- Cinematic view on a flight (travel.cinema, off by default): the camera cuts from one shot to another all along
-- the flight, as the replay cameras of racing games do: a hard cut, then the shot drifts slowly. Six shots, drawn
-- without the same one twice in a row, each lasting 7 to 12 seconds:
--   chase (behind, middle distance), alongside (a side, close), front (in front of the mount, backing away),
--   crane (far and looking down), orbit (a slow turn around the mount), shoulder (very close, three quarters behind).
--
-- Only the camera's own moves are used: the yaw and pitch by the game's turning moves (counted, Camera.lua's
-- ns.CameraAxis, the game gives no reading of them), the distance by CameraZoomIn/Out (they add up on the
-- destination, so the distance wanted is followed from the one sent: Wanderer's own request counted, never a
-- reading taken while the camera moves). No setting of the game is written (it would stop the camera where it is).
--
-- It ends, everything put back (yaw and pitch undone, the distance given back to the travel mode's), when the flight
-- ends, in a fight, a conversation, a loading screen, or when the mode or Wanderer is switched off. When you touch
-- the camera yourself (wheel, drag, view keys) it stops at once and leaves it to you for the rest of the flight; the
-- turns it made are then undone on landing.
-- What it does is told in WandererDB.cinemaTrace (the last 150 lines), to be read outside the game.

local U = ns.Util
local Safe, Clean = U.Safe, U.Clean

local FIRST_SHOT = 4 -- seconds after take-off: the travel mode's camera has stepped back by then
local SHOT_MIN, SHOT_MAX = 7, 12 -- seconds a shot lasts
local TICK = 0.5 -- seconds between two looks
local ZOOM_MIN, ZOOM_MAX = 2, 30 -- yards: the distances asked stay in
local CUT_SPEED = 1 -- shares of the game's pitch speed for a cut that must be a move (a late stop costs few degrees)

-- A shot: where the camera goes from behind the mount (degrees: yaw right positive, pitch up positive; zoom in
-- yards), then how it drifts (degrees or yards a second). mirror: the side is drawn each time.
local SHOTS = {
	{ name = "chase", yaw = 0, pitch = 4, zoom = 11, yawDrift = 1.2, mirror = true },
	{ name = "alongside", yaw = 90, pitch = 2, zoom = 7, yawDrift = 1.5, mirror = true },
	{ name = "front", yaw = 180, pitch = 3, zoom = 6, zoomDrift = 0.5 },
	{ name = "crane", yaw = 40, pitch = 32, zoom = 22, yawDrift = 2, pitchDrift = -0.6, mirror = true },
	{ name = "orbit", yaw = 25, pitch = 8, zoom = 10, yawDrift = 12, mirror = true },
	{ name = "shoulder", yaw = 35, pitch = 3, zoom = 4.5, yawDrift = 1, mirror = true },
}

local yawAxis, pitchAxis
local flight = false -- a flight is followed (the shots running, or left to the player)
local running = false -- the shots go on
local token = 0 -- one per flight: a late timer of a flight ended does nothing
local ours = false -- (a move asked by Wanderer, not by the player)
local last -- the shot before
local shotEnds, shotNumber = 0, 0
local base, dest -- the distance of the travel mode, and where Wanderer sent the camera
local zoomRate, zoomOwed = 0, 0 -- the shot's drift of distance, and what is not yet sent

local function Trace(text, ...)
	if type(WandererDB) ~= "table" then return end
	local trace = WandererDB.cinemaTrace
	if type(trace) ~= "table" then trace = {} WandererDB.cinemaTrace = trace end
	local ok, line = pcall(string.format, text, ...)
	trace[#trace + 1] = string.format("%s %.1f %s", date and date("%H:%M:%S") or "", GetTime(), ok and line or text)
	while #trace > 150 do table.remove(trace, 1) end
end
ns.CinemaTrace = Trace

local function On()
	return ns.db and ns.db.enabled and ns.db.travel.enabled and ns.db.travel.cinema and true or false
end

-- Wanderer's own move: the hooks watching the player's hand let it pass.
local function Mine(fn, ...)
	ours = true
	local ok = pcall(fn, ...)
	ours = false
	return ok
end

local function Axes()
	if not yawAxis then yawAxis, pitchAxis = ns.CameraAxis("yaw"), ns.CameraAxis("pitch") end
end

-- The way round to an angle, from where the camera is: -180 to 180.
local function Shortest(degrees) return (degrees + 180) % 360 - 180 end

-- Both axes brought to an angle (the yaw cut at once, the pitch by a fast move); the seconds it takes.
local function Aim(yaw, pitch)
	local wait = 0
	local turn = Shortest(yaw - yawAxis.Total())
	if math.abs(turn) >= 0.5 then
		Mine(function() wait = math.max(wait, yawAxis.Cut(turn > 0 and 1 or -1, math.abs(turn))) end)
	end
	local tilt = pitch - pitchAxis.Total()
	if math.abs(tilt) >= 0.5 then
		Mine(function()
			pitchAxis.Move(tilt > 0 and 1 or -1, CUT_SPEED, math.abs(tilt))
			wait = math.max(wait, math.abs(tilt) / pitchAxis.Rate(CUT_SPEED))
		end)
	end
	return wait
end

-- The distance sent to a value (from the one sent before): CameraZoomIn/Out add up on the destination.
local function ZoomTo(distance, free)
	if not free then distance = math.max(ZOOM_MIN, math.min(ZOOM_MAX, distance)) end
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
	pitchAxis.Stop()
	zoomRate, zoomOwed = 0, 0
end

-- Yaw and pitch back to where they were at take-off (the turns counted, the moves ended).
local function Undo()
	StopMoves()
	local yaw, pitch = yawAxis.Total(), pitchAxis.Total()
	Aim(0, 0)
	return yaw, pitch
end

-- A shot: cut to it, then let it drift.
local function NextShot()
	local pool = {}
	for _, shot in ipairs(SHOTS) do
		if shot.name ~= last then pool[#pool + 1] = shot end
	end
	local shot = pool[math.random(#pool)]
	last = shot.name
	shotNumber = shotNumber + 1
	local side = (shot.mirror and math.random(2) == 1) and -1 or 1
	local length = SHOT_MIN + math.random() * (SHOT_MAX - SHOT_MIN)
	local yaw, pitch = shot.yaw * side, shot.pitch
	local zoom = ZoomTo(shot.zoom)
	StopMoves()
	local wait = Aim(yaw, pitch)
	shotEnds = GetTime() + length
	zoomRate = shot.zoomDrift or 0
	Trace("shot %d %s: yaw %.0f pitch %.0f zoom %.1f, drift yaw %.1f pitch %.1f zoom %.1f per second, %.1f seconds",
		shotNumber, shot.name, yaw, pitch, zoom, (shot.yawDrift or 0) * side, shot.pitchDrift or 0, zoomRate, length)
	-- The drift starts once the cut is over (a cut that is a move takes a moment).
	local mine = token
	C_Timer.After(wait + 0.05, function()
		if mine ~= token or not running then return end
		Mine(function()
			if shot.yawDrift then
				local rate = yawAxis.Rate(1)
				yawAxis.Move(side * (shot.yawDrift < 0 and -1 or 1), math.abs(shot.yawDrift) / rate)
			end
			if shot.pitchDrift then
				pitchAxis.Move(shot.pitchDrift < 0 and -1 or 1, math.abs(shot.pitchDrift) / pitchAxis.Rate(1))
			end
		end)
	end)
end

-- The end: moves stopped, yaw and pitch undone, the distance given back (returned: where the camera was sent, for
-- the travel mode to bring it to yours). The player's own camera is left as it is until the landing.
local function Finish(reason, handed)
	if not flight then return end
	flight, running = false, false
	token = token + 1
	Axes()
	local yaw, pitch = Undo()
	local zoom = dest
	if handed then
		zoom = nil -- (the distance is the player's)
	elseif zoom and base then
		ZoomTo(base, true)
		zoom = base
	end
	Trace("end (%s): yaw %.0f and pitch %.0f undone, distance %s", reason, yaw, pitch, zoom and string.format("%.1f", zoom) or "yours")
	dest = nil
	return zoom
end

-- The player's hand on the camera: it stops, and what it did waits for the landing.
local function Taken(what)
	if not running then return end
	running = false
	token = token + 1
	Axes()
	StopMoves()
	Trace("stopped: the camera is yours (%s)", tostring(what))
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
		if math.abs(zoomOwed) >= 0.2 then
			ZoomTo(dest + zoomOwed)
			zoomOwed = 0
		end
	end
	if GetTime() >= shotEnds then NextShot() end
	C_Timer.After(TICK, function() Tick(mine) end)
end

-- Called by the travel mode once the flight is on (base: the distance it asked, nil if it did not step back).
function ns.TravelCamStart(distance)
	if flight or not On() or not (Clean(Safe(UnitOnTaxi, "player"))) then return end
	if InCombatLockdown() or ns.sceneActive then return end
	if not (ns.CameraAxis and CameraZoomIn and CameraZoomOut) then return Trace("no camera moves: nothing started") end
	Axes()
	StopMoves()
	yawAxis.Reset()
	pitchAxis.Reset()
	flight, running, last = true, true, nil
	shotNumber = 0
	token = token + 1
	base = distance or Clean(Safe(GetCameraZoom))
	dest = base
	Trace("start: distance %s, first shot in %d seconds", base and string.format("%.1f", base) or "?", FIRST_SHOT)
	shotEnds = GetTime() + FIRST_SHOT
	local mine = token
	C_Timer.After(FIRST_SHOT, function()
		if mine ~= token or not running then return end
		if not On() or InCombatLockdown() or ns.sceneActive then return Finish("not calm") end
		NextShot()
		C_Timer.After(TICK, function() Tick(mine) end)
	end)
end

-- The flight ends (or something calls for the camera): everything put back; where the camera was sent is returned.
function ns.TravelCamStop(reason)
	return Finish(reason or "stopped", not running and flight)
end

-- (the setting changed in flight: off, everything back at once)
function ns.RefreshTravelCam()
	if flight and not On() then Finish("setting off") end
end

function ns.InitTravelCam()
	-- A move started before a /reload: stopped (the pitch; Away stops the yaw).
	Safe(MoveViewUpStop)
	Safe(MoveViewDownStop)
	-- The player's hand: the wheel, a dragged click, the keys of the view. Wanderer's own calls are let through.
	if hooksecurefunc then
		for _, name in ipairs({ "CameraZoomIn", "CameraZoomOut", "CameraOrSelectOrMoveStart", "TurnOrActionStart",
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
	events:SetScript("OnEvent", function(_, event)
		if not flight then return end
		Finish(event == "PLAYER_REGEN_DISABLED" and "fight" or event == "PLAYER_LOGOUT" and "reload"
			or "conversation", not running)
	end)
end
