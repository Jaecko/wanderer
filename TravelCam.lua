local _, ns = ...

-- Cinematic view on a flight (travel.cinema, off by default): the camera glides slowly from one view to the next all
-- along the flight, to take in the old world (never a cut, nothing close, nothing from above). Six views, drawn without
-- the same one twice in a row, each held 10 to 14 seconds after a glide of 4 to 9:
--   vista (the land beside, near the horizon), far (the rider small in the sky, at the game's farthest), orbit (a slow
--   turn around the rider), follow (behind, from afar), horizon (three quarters ahead, the land going by), reveal
--   (stepping back slowly).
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
local SHOT_MIN, SHOT_MAX = 10, 14 -- seconds a shot lasts, once the camera has glided to it
local GLIDE = 8 -- degrees a second at most while the camera glides from one shot to the next (never a cut)
local GLIDE_MIN, GLIDE_MAX = 4, 9 -- seconds a glide takes
local TICK = 0.25 -- seconds between two looks (the distance moves in small steps)
local ZOOM_MIN, ZOOM_MAX = 2, 39 -- yards: the distances asked stay in (the game keeps its own farthest)
local CUT_SPEED = 1 -- shares of the game's pitch speed for a cut that must be a move (a late stop costs few degrees)

-- A shot: where the camera goes from behind the mount (degrees: yaw right positive, pitch up positive; zoom in
-- yards), then how it drifts, slowly (degrees or yards a second). mirror: the side nearer the camera is taken.
-- Made for the old world seen from the sky: the landscape looked at, the rider small in it, slow turns; nothing close,
-- nothing from above.
local SHOTS = {
	{ name = "vista", yaw = 95, pitch = 0, zoom = 18, yawDrift = 0.6, mirror = true }, -- the land beside, near the horizon
	{ name = "far", yaw = 20, pitch = 0, zoom = 39, zoomDrift = 0.15, mirror = true }, -- the rider small in the sky
	{ name = "orbit", yaw = 35, pitch = 0, zoom = 15, yawDrift = 3.5, mirror = true }, -- a slow turn around the rider
	{ name = "follow", yaw = 0, pitch = 0, zoom = 17, yawDrift = 0.5, mirror = true }, -- behind, from afar
	{ name = "horizon", yaw = 150, pitch = 0, zoom = 20, yawDrift = 0.8, mirror = true }, -- three quarters ahead, the land going by
	{ name = "reveal", yaw = 50, pitch = 0, zoom = 12, zoomDrift = 0.8, mirror = true }, -- stepping back, the land showing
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
local zoomTarget -- while gliding: the distance the glide goes to (the rate stops there)
-- The yaw turned in small exact cuts, every frame (the game's turning moves are timed, their stop always a little late:
-- counted, they drift, and the landing would not find the camera where it was). yawLeft: degrees of a glide still to
-- turn (nil while drifting); yawRate: degrees a second, signed.
local yawLeft, yawRate = nil, 0
-- The end: the camera put right behind the character, a fixed place (one of the game's views set back to its own
-- default, then glided to by the game itself: no counting, no drift, whatever the camera did meanwhile, the player's
-- turns included), then at the player's distance once the glide is over.
local VIEW = 5
local BLEND = 1.5 -- seconds the game's glide takes, before the distance
-- The farthest the camera may go, raised for the view only (the far shot: the rider small in the sky), the player's
-- own value given back once the camera came back near (kept through a /reload or a crash, put back at the next login).
local REACH_CVAR, REACH_FAR, REACH_BACK = "cameraDistanceMaxZoomFactor", 2.6, 3
local function Reach(on)
	if on then
		local now = tonumber(Clean(Safe(GetCVar, REACH_CVAR)))
		if now and now < REACH_FAR and ns.Kept("cinemaReach") == nil then
			ns.Keep("cinemaReach", tostring(now))
			Safe(SetCVar, REACH_CVAR, tostring(REACH_FAR))
		end
		return
	end
	local old = ns.Kept("cinemaReach")
	if old == nil then return end
	ns.Keep("cinemaReach", nil)
	Safe(SetCVar, REACH_CVAR, old)
end
local yawDriver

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
	pitchAxis.Stop()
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

-- Both axes and the distance glide to a shot, together, slowly; the seconds it takes.
local function Glide(yaw, pitch, zoom)
	local turn = Shortest(yaw - yawAxis.Total())
	local tilt = pitch - pitchAxis.Total()
	local seconds = math.max(GLIDE_MIN, math.min(GLIDE_MAX, math.max(math.abs(turn), math.abs(tilt)) / GLIDE))
	if math.abs(turn) >= 0.5 then YawTurn(turn / seconds, turn) end
	Mine(function()
		if math.abs(tilt) >= 0.5 then
			pitchAxis.Move(tilt > 0 and 1 or -1, math.abs(tilt) / seconds / pitchAxis.Rate(1), math.abs(tilt))
		end
	end)
	zoom = math.max(ZOOM_MIN, math.min(Farthest(), zoom))
	if dest then zoomTarget, zoomRate = zoom, (zoom - dest) / seconds end
	return seconds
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
	-- (the side nearer where the camera is: the shortest glide)
	local side = 1
	if shot.mirror then
		local now = yawAxis.Total()
		side = math.abs(Shortest(-shot.yaw - now)) < math.abs(Shortest(shot.yaw - now)) and -1 or 1
	end
	local length = SHOT_MIN + math.random() * (SHOT_MAX - SHOT_MIN)
	local yaw, pitch, zoom = shot.yaw * side, shot.pitch, shot.zoom
	StopMoves()
	local wait = Glide(yaw, pitch, zoom)
	shotEnds = GetTime() + wait + length
	Trace("shot %d %s: yaw %.0f pitch %.0f zoom %.1f, drift yaw %.1f pitch %.1f zoom %.1f per second, %.1f seconds",
		shotNumber, shot.name, yaw, pitch, zoom, (shot.yawDrift or 0) * side, shot.pitchDrift or 0, zoomRate, length)
	-- The drift starts once the glide is over.
	local mine = token
	C_Timer.After(wait + 0.05, function()
		if mine ~= token or not running then return end
		zoomTarget, zoomRate = nil, shot.zoomDrift or 0
		YawTurn(side * (shot.yawDrift or 0))
		Mine(function()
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
	-- (the farthest given back once the camera came back near: at once on a logout)
	if reason == "reload" then Reach(false)
	else
		local mine = token
		C_Timer.After(REACH_BACK, function() if mine == token and not flight then Reach(false) end end)
	end
	Axes()
	if SetView and ResetView then
		StopMoves()
		Mine(ResetView, VIEW)
		Mine(SetView, VIEW)
		-- (the distance: at the landing, the one you had before the flight; else the one of the flight)
		local target = reason == "landing" and (ns.Kept("travelZoom") or base) or base
		if reason ~= "reload" and target then
			C_Timer.After(BLEND, function()
				if flight then return end
				local now = Clean(Safe(GetCameraZoom))
				if not now then return end
				if now > target + 0.1 then Mine(CameraZoomIn, now - target)
				elseif now < target - 0.1 then Mine(CameraZoomOut, target - now) end
			end)
		end
		Trace("end (%s): the camera behind the character, distance %s", reason, target and string.format("%.1f", target) or "the view's")
		yawAxis.Reset()
		pitchAxis.Reset()
		dest = nil
		-- (the travel mode leaves the distance to this)
		return { behind = true }
	end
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
		-- (a glide stops at its distance)
		if zoomTarget and ((zoomRate > 0 and dest + zoomOwed >= zoomTarget) or (zoomRate < 0 and dest + zoomOwed <= zoomTarget)) then
			zoomOwed, zoomRate = zoomTarget - dest, 0
		end
		if math.abs(zoomOwed) >= 0.2 or (zoomRate == 0 and zoomOwed ~= 0) then
			ZoomTo(dest + zoomOwed)
			zoomOwed = 0
		end
	end
	if GetTime() >= shotEnds then NextShot() end
	C_Timer.After(TICK, function() Tick(mine) end)
end

-- Called by the travel mode once the flight is on (base: the distance it asked, nil if it did not step back).
local function Begin(distance, delay)
	delay = delay or FIRST_SHOT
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
	Reach(true)
	base = distance or Clean(Safe(GetCameraZoom))
	-- (the travel mode's step back stops at the game's farthest: counted from there, never past it)
	if base then base = math.min(base, Farthest()) end
	dest = base
	Trace("start: distance %s, first shot in %.1f seconds (turn %s)", base and string.format("%.1f", base) or "?", delay,
		type(rawget(_G, "FlipCameraYaw")) == "function" and "exact" or "timed")
	shotEnds = GetTime() + delay
	local mine = token
	C_Timer.After(delay, function()
		if mine ~= token or not running then return end
		if not On() or InCombatLockdown() or ns.sceneActive then return Finish("not calm") end
		NextShot()
		C_Timer.After(TICK, function() Tick(mine) end)
	end)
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
	-- (asked by its button: the camera settled long ago, the first view at once)
	if wanted then Begin(nil, 0.1) elseif flight then Finish("button off") end
	if ShowButton then ShowButton() end
end

-- The flight ends (or something calls for the camera): everything put back; where the camera was sent is returned.
function ns.TravelCamStop(reason)
	wanted = false
	if ShowButton then ShowButton() end
	return Finish(reason or "stopped", not running and flight)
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
	if flight and not On() then Finish("setting off") end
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
	events:SetScript("OnEvent", function(_, event)
		if not flight then return end
		Finish(event == "PLAYER_REGEN_DISABLED" and "fight" or event == "PLAYER_LOGOUT" and "reload"
			or "conversation", not running)
	end)
end
