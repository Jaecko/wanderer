local _, ns = ...
local L = ns.L

-- The atlas: the big map, in a window of ours, opened by the game's map key. The map's own pictures (those the
-- game draws), your quests and their objectives, your route, your notes, the world's places; one panel to read a
-- place instead of a pile of tooltips. Nothing of the game's own map is touched, so anything can be done here in
-- a fight too; the game's map stays one click away. This file is the canvas: the pictures, the zoom, the pan, the
-- window. What is drawn on it and the panels are in AtlasContent.lua.

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin
-- (the family's gold: its accents)
local GOLD = Skin and Skin.COLORS.gold
-- (the ground under the map, and the veil under words laid on it)
ns.DEEP = Skin.Tint({ 0.04, 0.07, 0.11, 1 }, { 0.024, 0.086, 0.094, 1 })
ns.VEIL = Skin.Tint({ 0.05, 0.08, 0.13, 0.82 }, { 0.027, 0.098, 0.106, 0.85 })
local Safe, Clean = U and U.Safe, U and U.Clean
-- (the maps the game ships but never shows, dungeon floors and caves, answered as its own: Underground.lua)
local C_Map = ns.MapAPI or C_Map

local WIDTH_MOST, HEIGHT_MOST = 1320, 820
local WIDTH_LEAST, HEIGHT_LEAST = 860, 540
local SCREEN_SHARE = 0.88
local TOP = 56
local GAME_TOP = 36 -- (the game look: the heading in the game's bar, one line of actions over the map)
-- (the heading's words larger: the map begins lower, under them)
local function Top() return Skin.GameWindows() and GAME_TOP or TOP + math.floor(34 * (math.max(1, Skin.TextScale()) - 1) + 0.5) end
local RIGHT_COLUMN = 290
local STRIP = 44
local ZOOMS = { 1, 1.6, 2.5, 4, 6 }
local ZOOM_SPEED = 14
local GLIDE_TIME = 0.55 -- seconds of a glide into a zone or back out to the map around it
local FADE_TIME = 0.3 -- two maps with no tie (another continent): a soft fade from one to the other
local DIVE_FILL = 0.75 -- the wheel goes into the zone under the mouse once it would fill this much of the canvas
local DRAG_LEAST = 4 -- pixels before a press on the map is a drag
local FOLLOW_EVERY = 0.1 -- seconds between two readings of where you are
local EASTERN_KINGDOMS = 1415 -- (where nothing says where you are)
-- The other addons that are this same big map: the key stays theirs.

local window, ui
local map, mapWide, mapTall -- the map shown, the size of its pictures
local fit, zoom, zoomGoal, anchorX, anchorY, anchorMapX, anchorMapY = 1, 1, 1, 0, 0, 0, 0
local offsetX, offsetY = 0, 0
local press -- the press under way on the map
local tiles, land
local canvas, ghost -- the map shown and the one just left (drawn once more while the new one comes in)
local glide -- the glide under way from one map to another
local followedAt = 0

function ns.AtlasFrame() return window end
function ns.AtlasMap() return map end
function ns.AtlasZoom() return zoom end
function ns.AtlasMapSize() return mapWide, mapTall end
function ns.AtlasUI() return ui end

local function Db()
	local db = ns.DB()
	db.atlas = type(db.atlas) == "table" and db.atlas or {}
	return db.atlas
end
ns.AtlasDb = Db

local function MapInfo(id)
	local info = id and Safe(C_Map.GetMapInfo, id)
	return type(info) == "table" and info or nil
end

-- The controller's cursor on the map (below): its place on the canvas, and whether it is what the controller is using.
local padOn, padX, padY = false, 0, 0

-- The projection -----------------------------------------------------------------------------------------------

local function Scale() return math.max(fit * zoom, 0.01) end
ns.AtlasScale = Scale

-- A place of the map (0 to 1) -> the canvas (pixels from its top left).
function ns.AtlasProject(x, y) return offsetX + x * mapWide * Scale(), offsetY + y * mapTall * Scale() end

-- The cursor on the canvas, and on the map (nil, nil: off it).
function ns.AtlasCursor()
	local cx, cy
	if padOn then
		cx, cy = padX, padY
	else
		local x, y = GetCursorPosition()
		local scale = ui.clip:GetEffectiveScale()
		cx, cy = x / scale - (ui.clip:GetLeft() or 0), (ui.clip:GetTop() or 0) - y / scale
	end
	local mx, my = (cx - offsetX) / (mapWide * Scale()), (cy - offsetY) / (mapTall * Scale())
	if mx < 0 or mx > 1 or my < 0 or my > 1 then return cx, cy, nil, nil end
	return cx, cy, mx, my
end

-- Whether that cursor is the controller's now.
function ns.AtlasPadCursor() return padOn end

local function Clamp()
	local wide, tall = ui.clip:GetWidth(), ui.clip:GetHeight()
	local drawnWide, drawnTall = mapWide * Scale(), mapTall * Scale()
	if drawnWide <= wide then offsetX = (wide - drawnWide) / 2 else offsetX = math.min(0, math.max(wide - drawnWide, offsetX)) end
	if drawnTall <= tall then offsetY = (tall - drawnTall) / 2 else offsetY = math.min(0, math.max(tall - drawnTall, offsetY)) end
end

-- A map's pictures at this scale, their top left this far from the canvas's (pixels of the canvas).
local function Place(frame, scale, x, y)
	scale = math.max(scale, 0.001)
	frame:SetScale(scale)
	frame:ClearAllPoints()
	frame:SetPoint("TOPLEFT", ui.clip, "TOPLEFT", x / scale, -y / scale)
end

-- Everything where the zoom and the pan say.
local function Apply()
	Clamp()
	Place(ui.world, Scale(), offsetX, offsetY)
	ns.AtlasPlacePins()
end

local function FitToCanvas()
	local wide, tall = ui.clip:GetWidth(), ui.clip:GetHeight()
	if not (mapWide and wide and wide > 0 and tall > 0) then return end
	fit = math.min(wide / mapWide, tall / mapTall)
end

-- The pictures ---------------------------------------------------------------------------------------------------

-- One map's pictures on a layer (the map shown, or the one just left during a glide): its size, nil without any.
local function DrawArt(on, id)
	on.tiles:ReleaseAll()
	on.land:ReleaseAll()
	-- (the game's own ground under its pictures: they are see-through in places)
	local groundAtlas = C_Map.GetMapArtBackgroundAtlas and Clean(Safe(C_Map.GetMapArtBackgroundAtlas, id))
	on.backdrop:SetShown(groundAtlas ~= nil and U.HasAtlas(groundAtlas))
	if on.backdrop:IsShown() then on.backdrop:SetAtlas(groundAtlas) end
	local layers = Safe(C_Map.GetMapArtLayers, id)
	local layer = type(layers) == "table" and layers[1]
	if not layer then return nil end
	local layerWide, layerTall = Clean(layer.layerWidth), Clean(layer.layerHeight)
	local tileWide, tileTall = Clean(layer.tileWidth), Clean(layer.tileHeight)
	if not (layerWide and layerTall and tileWide and tileTall) then return nil end
	on.frame:SetSize(layerWide, layerTall)
	local files = Safe(C_Map.GetMapArtLayerTextures, id, 1)
	local columns, rows = math.ceil(layerWide / tileWide), math.ceil(layerTall / tileTall)
	for row = 1, rows do
		for column = 1, columns do
			local file = type(files) == "table" and Clean(files[(row - 1) * columns + column])
			if file then
				local tile = on.tiles:Acquire()
				tile:SetSize(tileWide, tileTall)
				tile:ClearAllPoints()
				tile:SetPoint("TOPLEFT", on.frame, "TOPLEFT", (column - 1) * tileWide, -(row - 1) * tileTall)
				tile:SetTexture(file, nil, nil, "TRILINEAR")
				tile:Show()
			end
		end
	end
	-- What you explored, and the land of a continent's zones.
	local target = { width = layerWide, height = layerTall, Acquire = function()
		local texture = on.land:Acquire()
		texture:ClearAllPoints()
		return texture
	end }
	local info = MapInfo(id)
	local kind = info and Clean(info.mapType)
	if ns.WORLD_PIECES and ns.WORLD_PIECES[id] then
		ns.DrawLand(target, id, kind, true)
	else
		-- (our own maps, dungeon floors and caves: nothing explored to read from the game)
		if not (ns.Underground and ns.Underground.Ours(id)) then ns.DrawExplored(target, id) end
		if Enum and Enum.UIMapType and kind == Enum.UIMapType.Continent then ns.DrawLand(target, id, kind, false) end
	end
	return layerWide, layerTall
end

local function DrawTiles()
	local wide, tall = DrawArt(canvas, map)
	if not wide then return false end
	mapWide, mapTall = wide, tall
	return true
end

-- The glide from one map to another ------------------------------------------------------------------------------
-- Into a zone, the canvas flies to it while its own map comes in over the one around, which fades; back out, the map
-- around opens all about it. The two maps stay tied all along: each place stays where it was on the screen.

-- Where one map lies on another (0 to 1), nil when the game does not say.
local function RectOn(id, on)
	if id == on then return 0, 1, 0, 1 end
	local x0, x1, y0, y1 = Safe(C_Map.GetMapRectOnMap, id, on)
	x0, x1, y0, y1 = Clean(x0), Clean(x1), Clean(y0), Clean(y1)
	if not (x0 and x1 and y0 and y1) or x1 - x0 < 0.001 or y1 - y0 < 0.001 then return nil end
	return x0, x1, y0, y1
end

-- Whether a map lies inside another (a zone in its continent, in the world).
local function Inside(id, around)
	local at, steps = id, 0
	while at and at ~= 0 and steps < 12 do
		if at == around then return true end
		local info = MapInfo(at)
		at = info and Clean(info.parentMapID)
		steps = steps + 1
	end
	return false
end

-- How the map left follows the new one: at the new one's scale s and place x, y, the old one is at scale s * k, its
-- top left at x + dx * s, y + dy * s. Nil when the two maps have no tie the game can tell. (A map's pictures are not
-- always as tall for their width as its place on the other: the old one is then centred on its place, the gap halved.)
local function Tie(old, oldWide, oldTall, new)
	local around = Inside(new, old) and old or Inside(old, new) and new or nil
	if not around then return nil end
	local nx0, nx1, ny0, ny1 = RectOn(new, around)
	local ox0, ox1, oy0, oy1 = RectOn(old, around)
	if not (nx0 and ox0) then return nil end
	-- (the map around them, in pixels of the new map's own pictures)
	local spanX, spanY = mapWide / (nx1 - nx0), mapTall / (ny1 - ny0)
	local k = (ox1 - ox0) * spanX / oldWide
	return { k = k, dx = (ox0 - nx0) * spanX, dy = ((oy0 + oy1) / 2 - ny0) * spanY - oldTall * k / 2 }
end

local function Ease(t, from, to)
	local v = math.max(0, math.min(1, (t - from) / (to - from)))
	return v * v * (3 - 2 * v)
end

-- The glide stopped where it is (another map asked for): the old map put away, everything seen again.
local function StopGlide()
	if not glide then return end
	glide = nil
	ui.ghost:Hide()
	ghost.tiles:ReleaseAll()
	ghost.land:ReleaseAll()
	ui.world:SetAlpha(1)
	ui.overlay:SetAlpha(1)
end

-- The glide at its end at once (a press, a drag, a new size).
local function EndGlide()
	local done = glide
	if not done then return end
	StopGlide()
	zoom, zoomGoal = done.zoom, done.zoom
	offsetX, offsetY = done.x1, done.y1
	Apply()
end

local function GlideStep(elapsed)
	local g = glide
	-- (a frame that took long, the drawing of the maps at the start: the glide does not jump ahead for it)
	g.t = math.min(1, g.t + math.min(elapsed, 1 / 30) / g.time)
	local e = Ease(g.t, 0, 1)
	-- (the scale grows or shrinks evenly, the place looked at (the zone) travels in a straight line: it never swings)
	local scale = g.s0 * (g.s1 / g.s0) ^ e
	local fx, fy = g.fx * mapWide, g.fy * mapTall
	local lookX = g.x0 + fx * g.s0 + (g.x1 + fx * g.s1 - g.x0 - fx * g.s0) * e
	local lookY = g.y0 + fy * g.s0 + (g.y1 + fy * g.s1 - g.y0 - fy * g.s0) * e
	offsetX, offsetY = lookX - fx * scale, lookY - fy * scale
	zoom = scale / fit
	Place(ui.world, scale, offsetX, offsetY)
	if g.tie then Place(ui.ghost, scale * g.tie.k, offsetX + g.tie.dx * scale, offsetY + g.tie.dy * scale) end
	-- (the new map comes in first, under the old one that fades after it; the pins last, once the maps are still)
	ui.world:SetAlpha(Ease(g.t, 0, 0.55))
	ui.ghost:SetAlpha(1 - Ease(g.t, 0.25, 1))
	ui.overlay:SetAlpha(Ease(g.t, 0.55, 1))
	ns.AtlasPlacePins()
	if g.t >= 1 then EndGlide() end
end

-- The new map is drawn whole and placed: it glides there from where the map left (from) showed it.
-- lookX, lookY: the place under the mouse on the new map, which stays there, in or out.
local function StartGlide(from, lookX, lookY)
	if not (ui.ghost and from.wide) then return end
	local s1, x1, y1 = Scale(), offsetX, offsetY
	if not DrawArt(ghost, from.map) then return end
	local tie = Tie(from.map, from.wide, from.tall, map)
	local s0, x0, y0
	if tie then
		-- (the new map starts where the old one shows it)
		s0 = from.scale / tie.k
		x0, y0 = from.x - tie.dx * s0, from.y - tie.dy * s0
	else
		-- (no tie: the old map stays, the new one grows a little into place as it comes)
		Place(ui.ghost, from.scale, from.x, from.y)
		s0 = s1 * 0.94
		x0, y0 = x1 + mapWide * (s1 - s0) / 2, y1 + mapTall * (s1 - s0) / 2
	end
	-- The place looked at, on the new map: the one under the mouse, else the zone left when going out (smaller than the new map), else
	-- the new map's middle.
	local fx, fy = lookX or 0.5, lookY or 0.5
	if tie and tie.k < 1 and not lookX then
		fx = (tie.dx + from.wide * tie.k / 2) / mapWide
		fy = (tie.dy + from.tall * tie.k / 2) / mapTall
	end
	glide = { t = 0, time = tie and GLIDE_TIME or FADE_TIME, tie = tie, zoom = zoom, s0 = s0, x0 = x0, y0 = y0, s1 = s1, x1 = x1, y1 = y1,
		fx = fx, fy = fy }
	ui.ghost:SetAlpha(1)
	ui.ghost:Show()
	GlideStep(0)
end

-- Zoom and pan -------------------------------------------------------------------------------------------------

local function ZoomToward(goal, cx, cy)
	zoomGoal = math.max(ZOOMS[1], math.min(ZOOMS[#ZOOMS], goal))
	anchorX, anchorY = cx, cy
	local scale = Scale()
	anchorMapX, anchorMapY = (cx - offsetX) / scale, (cy - offsetY) / scale
end

-- The notch the zoom stands on.
local function ZoomIndex()
	local index = 1
	for at, value in ipairs(ZOOMS) do
		if value <= zoomGoal + 0.01 then index = at end
	end
	return index
end

-- One notch in or out, toward what is under the mouse.
local function Notch(direction, cx, cy)
	-- (the map's picture not known yet: nothing to zoom)
	if not mapWide then return end
	EndGlide()
	if not cx then cx, cy = ui.clip:GetWidth() / 2, ui.clip:GetHeight() / 2 end
	ZoomToward(ZOOMS[math.max(1, math.min(#ZOOMS, ZoomIndex() + direction))], cx, cy)
end
ns.AtlasNotch = Notch

-- The whole map again: always one click away; already whole, the map around it.
function ns.AtlasReset()
	EndGlide()
	if zoomGoal <= ZOOMS[1] then return ns.AtlasUp() end
	ZoomToward(ZOOMS[1], ui.clip:GetWidth() / 2, ui.clip:GetHeight() / 2)
end

-- A place brought to the middle, at this zoom or closer.
function ns.AtlasFocus(x, y, least)
	EndGlide()
	if least and zoomGoal < least then zoomGoal = least end
	zoom = zoomGoal
	offsetX = ui.clip:GetWidth() / 2 - x * mapWide * Scale()
	offsetY = ui.clip:GetHeight() / 2 - y * mapTall * Scale()
	Apply()
end

local function Animate(elapsed)
	if math.abs(zoom - zoomGoal) < 0.004 then
		if zoom ~= zoomGoal then
			zoom = zoomGoal
			offsetX, offsetY = anchorX - anchorMapX * Scale(), anchorY - anchorMapY * Scale()
			Apply()
			ns.AtlasDrawPins()
		end
		return
	end
	zoom = zoom + (zoomGoal - zoom) * math.min(1, elapsed * ZOOM_SPEED)
	offsetX, offsetY = anchorX - anchorMapX * Scale(), anchorY - anchorMapY * Scale()
	Apply()
end

-- The map shown ---------------------------------------------------------------------------------------------------

-- A dungeon's or a cave's floors over the map's corner, under the search box, on as many lines as the map's width asks
-- (nothing when it has one floor): a click shows another.
local function DrawFloors()
	if not (ui and ui.floors) then return end
	local floors, at = nil, nil
	if ns.Underground then floors, at = ns.Underground.Floors(map) end
	if not (floors and #floors > 1) then
		ui.floors:Hide()
		return
	end
	for index, id in ipairs(floors) do
		local button = ui.floorButtons[index]
		if not button then
			button = Skin.SmallButton(ui.floors, "", function(self)
				if self.map and self.map ~= map then
					Skin.Play("click")
					ns.AtlasSetMap(self.map)
				end
			end, nil, 22)
			-- (its words read over any drawing of the floor; the game look's button has a ground of its own)
			if not Skin.GameWindows() then
				local ground = button:CreateTexture(nil, "BACKGROUND", nil, -8)
				ground:SetAllPoints()
				ground:SetColorTexture(unpack(ns.VEIL))
			end
			ui.floorButtons[index] = button
		end
		local _, name = ns.Underground.Names(id)
		button.map = id
		button:SetLabel(Skin.Colorize(name or tostring(index), index == at and "gold" or "label"))
		button:Show()
	end
	for index = #floors + 1, #ui.floorButtons do ui.floorButtons[index]:Hide() end
	local wide = math.max(60, (ui.clip:GetWidth() or 0) - 16)
	ui.floors:ClearAllPoints()
	ui.floors:SetPoint("TOPLEFT", ui.clip, "TOPLEFT", 8, -(ui.side:IsShown() and 14 + ui.search:GetHeight() or 8))
	ui.floors:SetSize(wide, math.max(1, Skin.Flow(ui.floors, ui.floorButtons, 0, 0, wide, 4, 4)))
	ui.floors:Show()
end

-- smooth: glides there from the map shown (a click on a zone, back out, the wheel), else shown at once.
-- cx, cy (by the wheel): out to the map around, one notch out of the one left; into a zone, a notch closer; not whole
-- either way, what is under the mouse kept under it.
function ns.AtlasSetMap(id, smooth, cx, cy)
	if not id or not MapInfo(id) then return false end
	local before = map
	-- (where the map left lies on the canvas now, even halfway through a glide: the next one starts from there)
	local from = smooth and before and window and window:IsShown() and mapWide
		and { map = before, wide = mapWide, tall = mapTall, scale = Scale(), goal = fit * zoomGoal, x = offsetX, y = offsetY } or nil
	StopGlide()
	map = id
	while not DrawTiles() do
		-- (a place with no picture of its own, a dungeon's inside: the map around it)
		local info = MapInfo(map)
		local parent = info and Clean(info.parentMapID)
		if not (parent and parent ~= 0 and MapInfo(parent)) then
			-- (nothing to show all the way up: the map shown stays)
			map = before
			if map then DrawTiles() end
			return false
		end
		map = parent
	end
	FitToCanvas()
	zoom, zoomGoal = ZOOMS[1], ZOOMS[1]
	offsetX, offsetY = 0, 0
	local lookX, lookY
	local x0, x1, y0, y1
	if from and cx and Inside(before, map) then x0, x1, y0, y1 = RectOn(before, map) end
	if x0 then
		-- (the map left, a notch smaller than it was on the screen: the notch of this map nearest to that, always a step out)
		local step = ZOOMS[2] / ZOOMS[1]
		local wanted = from.goal * from.wide / step / ((x1 - x0) * mapWide * fit)
		for _, value in ipairs(ZOOMS) do
			if value < wanted * step - 0.001 and math.abs(math.log(value / wanted)) < math.abs(math.log(zoom / wanted)) then zoom = value end
		end
		zoomGoal = zoom
		-- (the place under the mouse on the map left, on this one)
		local u = math.max(0, math.min(1, (cx - from.x) / (from.wide * from.scale)))
		local v = math.max(0, math.min(1, (cy - from.y) / (from.tall * from.scale)))
		lookX, lookY = x0 + u * (x1 - x0), y0 + v * (y1 - y0)
		offsetX, offsetY = cx - lookX * mapWide * Scale(), cy - lookY * mapTall * Scale()
	end
	if from and cx and not x0 and map ~= before and Inside(map, before) then
		x0, x1, y0, y1 = RectOn(map, before)
		if x0 then
			-- (the zone a notch closer than the map left showed it: never whole, which would step back or move what is looked at;
			-- a small one, still far from filling the canvas: whole, already much closer)
			local wanted = from.scale * (x1 - x0) * from.wide * (ZOOMS[2] / ZOOMS[1]) / (mapWide * fit)
			if wanted >= DIVE_FILL then
				zoom = ZOOMS[#ZOOMS]
				for at = #ZOOMS, 2, -1 do
					if ZOOMS[at] >= wanted - 0.001 then zoom = ZOOMS[at] end
				end
				zoomGoal = zoom
				lookX = math.max(0, math.min(1, ((cx - from.x) / (from.wide * from.scale) - x0) / (x1 - x0)))
				lookY = math.max(0, math.min(1, ((cy - from.y) / (from.tall * from.scale) - y0) / (y1 - y0)))
				offsetX, offsetY = cx - lookX * mapWide * Scale(), cy - lookY * mapTall * Scale()
			end
		end
	end
	Apply()
	-- (a dungeon's floor looked at: the one opened next time there, until you stand on another)
	if ns.Underground and ns.Underground.IsDungeon(map) then Db().floor = map end
	-- (and a cave's, by the cave: the game never says which floor of a cave you stand on)
	if ns.Underground and ns.Underground.IsCave(map) then
		local floors = ns.Underground.Floors(map)
		Db().caveFloors = type(Db().caveFloors) == "table" and Db().caveFloors or {}
		Db().caveFloors[floors[1]] = map
	end
	DrawFloors()
	ns.AtlasMapChanged()
	if from and map ~= before then StartGlide(from, lookX, lookY) end
	return true
end

-- Up to the map around this one (a continent, the world); by the wheel (cx, cy), a notch out only.
function ns.AtlasUp(cx, cy)
	local info = MapInfo(map)
	local parent = info and Clean(info.parentMapID)
	if parent and parent ~= 0 and MapInfo(parent) then return ns.AtlasSetMap(parent, true, cx, cy) end
end

-- The wheel, as on one endless map: out of a map, the map around it as soon as the next notch would show it whole (whole is
-- for a click on it, the minus and the home buttons); in over a zone that would nearly fill
-- the canvas (or at the closest zoom), into that zone. A glide under way takes no more turns of the wheel.
local function Wheel(direction, cx, cy)
	-- (no picture of a map yet: nothing to zoom)
	if glide then return end
	if direction < 0 and mapWide and ZoomIndex() <= 2 then
		local info = MapInfo(map)
		local parent = info and Clean(info.parentMapID)
		-- (where it lies on the map around not known, a dungeon: whole first)
		if zoomGoal <= ZOOMS[1] or parent and parent ~= 0 and RectOn(map, parent) then
			if not cx then cx, cy = ui.clip:GetWidth() / 2, ui.clip:GetHeight() / 2 end
			if ns.AtlasUp(cx, cy) then return end
		end
	end
	if direction > 0 and cx and mapWide then
		local scale = Scale()
		local child = ns.AtlasChildAt((cx - offsetX) / (mapWide * scale), (cy - offsetY) / (mapTall * scale))
		if child then
			local index = ZoomIndex()
			local closer = fit * ZOOMS[math.min(#ZOOMS, index + 1)]
			local x0, x1, y0, y1 = RectOn(child, map)
			local fill = x0 and math.max((x1 - x0) * mapWide * closer / ui.clip:GetWidth(), (y1 - y0) * mapTall * closer / ui.clip:GetHeight()) or 0
			if (fill >= DIVE_FILL or index >= #ZOOMS) and ns.AtlasSetMap(child, true, cx, cy) then return end
		end
	end
	Notch(direction, cx, cy)
end

-- The map where you are: the dungeon you are in (its floor) or the cave you are inside, else the zone, else what is
-- around it.
local function WhereYouAre()
	local under = ns.Underground and ns.Underground.WhereYouAre(Db().floor, Db().caveFloors)
	if under then return under end
	local here = Clean(Safe(C_Map.GetBestMapForUnit, "player"))
	return here or Db().map or EASTERN_KINGDOMS
end

local function Relayout()
	if not (ui and map) then return end
	EndGlide()
	local walking = Db().walk and true or false
	ui.side:SetShown(not walking)
	ui.card:SetShown(not walking)
	ui.clip:ClearAllPoints()
	ui.clip:SetPoint("TOPLEFT", window, "TOPLEFT", ui.margin, -Top())
	ui.card:SetPoint("TOPRIGHT", window, "TOPRIGHT", -ui.margin, -Top())
	ui.clip:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -ui.margin - (walking and 0 or RIGHT_COLUMN + 10), ui.margin + STRIP)
	window:SetAlpha(walking and 0.82 or 1)
	FitToCanvas()
	Apply()
	ns.AtlasFitLegend()
	ns.AtlasFitSearch()
	ns.AtlasFitText()
	DrawFloors()
	-- (the route's steps along the bottom: as many as the new width holds)
	ns.AtlasDrawStrip()
end
ns.AtlasRelayout = Relayout

function ns.AtlasWalk()
	Db().walk = not Db().walk or nil
	Skin.Play("click")
	Relayout()
	ns.AtlasDrawHeader()
end

-- The mouse on the map ---------------------------------------------------------------------------------------------

local function ChildAt(x, y)
	-- (a cave of the zone shown, under its place: the wheel goes down into it, as into a zone)
	local cave = ns.Underground and ns.Underground.CaveAt(map, x, y)
	if cave then return cave, (ns.Underground.Names(cave)) end
	local info = Safe(C_Map.GetMapInfoAtPosition, map, x, y)
	local child = type(info) == "table" and Clean(info.mapID)
	if child and child ~= map then return child, Clean(info.name) end
	return nil
end
ns.AtlasChildAt = ChildAt

local function PressDown(_, button)
	if button ~= "LeftButton" and button ~= "RightButton" then return end
	-- (a press during a glide: the map where it was going, and the press works there)
	EndGlide()
	local cx, cy = ns.AtlasCursor()
	press = { button = button, cx = cx, cy = cy, ox = offsetX, oy = offsetY }
end

local function PressUp(_, button)
	local done = press
	press = nil
	if not done or done.moved or done.button ~= button then return end
	local _, _, mx, my = ns.AtlasCursor()
	if mx then ns.AtlasClick(button, mx, my) end
end

local function PressMove()
	if not press or press.button ~= "LeftButton" then return end
	local cx, cy = ns.AtlasCursor()
	if not press.moved and math.abs(cx - press.cx) + math.abs(cy - press.cy) < DRAG_LEAST then return end
	press.moved = true
	offsetX, offsetY = press.ox + cx - press.cx, press.oy + cy - press.cy
	Apply()
end

-- The controller on the map, as on the game's: the left stick moves a cursor drawn with two lines, the map follows at
-- its edges, the right stick zooms toward it, the bottom button acts where it stands. The left stick is taken as the
-- game's own cursor takes it, on a frame of ours (the character does not walk meanwhile); nothing of the game's cursor
-- is touched (its state belongs to the game, written from here it would block it). In the walking mode, nothing: the
-- map is there to walk with.
local PAD_SPEED, PAD_DEAD, PAD_EDGE, PAD_PAN, PAD_REACH = 620, 0.18, 36, 520, 16
local padPin, padLook
local stickX, stickY = 0, 0

-- The cursor's hint: the controller's own icons when the game has them, else the words; on a pin, the left
-- button opens its card, and the top one too on your own steps and notes (their right click).
local function PadHint()
	if not (padLook and padLook.hint) then return end
	local data = padPin and padPin.data
	local own = data and (data.kind == "step" or data.kind == "note")
	local keys = Skin.PadKeys({ { "PADLSTICKAXIS", "MAP" }, { "PADRSTICKAXIS", "ZOOM" }, { "PAD1", "CHOOSE" },
		{ "PAD3", data and "PLACE" or "NOTE" }, { "PAD4", own and "PLACE" or "BACK" } })
	padLook.hint:SetText(keys or L.ATLAS_PAD_HINT)
end

local function PadFeel(pin)
	if pin == padPin then return end
	local leaving = padPin
	padPin = pin
	if leaving and leaving:GetScript("OnLeave") then leaving:GetScript("OnLeave")(leaving) end
	if pin and pin:GetScript("OnEnter") then pin:GetScript("OnEnter")(pin) end
	PadHint()
end

local function PadLeave()
	local was = padOn
	if padOn then ui.overCanvas = false end
	padOn = false
	PadFeel(nil)
	-- (the list's chosen button speaks again of its own keys)
	if was then Skin.PadRefreshHint() end
end

local function PadLook()
	if padLook then return padLook end
	padLook = CreateFrame("Frame", nil, ui.clip)
	padLook:Hide()
	padLook:SetAllPoints()
	padLook:SetScript("OnShow", function(self)
		if self.EnableGamePadStick then self:EnableGamePadStick(true) end
		PadHint()
	end)
	padLook:SetScript("OnHide", function(self)
		if self.EnableGamePadStick then self:EnableGamePadStick(false) end
		stickX, stickY = 0, 0
	end)
	-- (true: left to the game, the right stick; false: taken)
	pcall(padLook.SetScript, padLook, "OnGamePadStick", function(_, stick, x, y)
		if stick ~= "Left" then return true end
		stickX, stickY = x, y
		return false
	end)
	padLook:SetFrameLevel(ui.overlay:GetFrameLevel() + 20)
	local function Line()
		local line = padLook:CreateTexture(nil, "OVERLAY")
		line:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.55)
		return line
	end
	padLook.across, padLook.down = Line(), Line()
	padLook.across:SetHeight(1)
	padLook.down:SetWidth(1)
	padLook.dot = padLook:CreateTexture(nil, "OVERLAY", nil, 1)
	padLook.dot:SetSize(7, 7)
	padLook.dot:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 1)
	padLook.hint = Skin.Text(padLook, "GameFontHighlight", "text")
	padLook.hint:SetPoint("BOTTOMLEFT", 8, 8)
	padLook.hint:SetText(L.ATLAS_PAD_HINT)
	padLook.hint:SetShadowOffset(1, -1)
	padLook.hint:SetShadowColor(0, 0, 0, 1)
	return padLook
end

local function PadPinUnder()
	local left, top = ui.clip:GetLeft(), ui.clip:GetTop()
	if not (left and top) then return nil end
	local best, bestDistance = nil, PAD_REACH ^ 2
	for _, pin in ipairs(ui.pins) do
		if pin:IsShown() and pin.data then
			local x, y = pin:GetCenter()
			if x then
				local distance = (x - left - padX) ^ 2 + (top - y - padY) ^ 2
				if distance < bestDistance then best, bestDistance = pin, distance end
			end
		end
	end
	return best
end

local function PadMove(elapsed)
	local holds = Skin.PadHolds(window) and not Db().walk
	if not holds then
		if padLook then padLook:Hide() end
		return PadLeave()
	end
	local look = PadLook()
	look:Show()
	local wide, tall = ui.clip:GetWidth(), ui.clip:GetHeight()
	if padX <= 0 and padY <= 0 then padX, padY = wide / 2, tall / 2 end
	local x, y = stickX, stickY
	if math.abs(x) > PAD_DEAD or math.abs(y) > PAD_DEAD then
		-- (the stick during a glide: the glide ends where it was going, the stick moves from there)
		if glide then EndGlide() end
		if not padOn then
			padOn = true
			Skin.PadRefreshHint()
		end
		padOn, ui.overCanvas = true, true
		padX = math.max(0, math.min(wide, padX + x * PAD_SPEED * elapsed))
		padY = math.max(0, math.min(tall, padY - y * PAD_SPEED * elapsed))
		local panX = (padX < PAD_EDGE and x < 0 or padX > wide - PAD_EDGE and x > 0) and -x or 0
		local panY = (padY < PAD_EDGE and y > 0 or padY > tall - PAD_EDGE and y < 0) and y or 0
		if panX ~= 0 or panY ~= 0 then
			offsetX, offsetY = offsetX + panX * PAD_PAN * elapsed, offsetY + panY * PAD_PAN * elapsed
			Apply()
		end
	end
	look.across:ClearAllPoints()
	look.across:SetPoint("LEFT", ui.clip, "TOPLEFT", 0, -padY)
	look.across:SetPoint("RIGHT", ui.clip, "TOPRIGHT", 0, -padY)
	look.down:ClearAllPoints()
	look.down:SetPoint("TOP", ui.clip, "TOPLEFT", padX, 0)
	look.down:SetPoint("BOTTOM", ui.clip, "BOTTOMLEFT", padX, 0)
	look.dot:ClearAllPoints()
	look.dot:SetPoint("CENTER", ui.clip, "TOPLEFT", padX, -padY)
	PadFeel(padOn and PadPinUnder() or nil)
end

-- The bottom button where the cursor stands, the top one as a right click, the right stick's zoom: only while the
-- stick is what is being used (the cross goes back to the list).
local function PadClick()
	if not padOn then return false end
	if padPin then
		padPin:Click("LeftButton")
		return true
	end
	PressDown(nil, "LeftButton")
	PressUp(nil, "LeftButton")
	return true
end

local function PadRight()
	if not padOn then return false end
	if padPin then
		padPin:Click("RightButton")
		return true
	end
	PressDown(nil, "RightButton")
	PressUp(nil, "RightButton")
	return true
end

local function PadNote()
	if not padOn then return false end
	-- (on a pin: its place card, as its right click opens it)
	if padPin and padPin.data then
		ns.AtlasPlaceCard(padPin.data, padPin)
		return true
	end
	local _, _, x, y = ns.AtlasCursor()
	if x then ns.NoteCard(map, x, y) end
	return true
end

local function PadWheel(delta)
	if not padOn then return false end
	Wheel(delta > 0 and 1 or -1, padX, padY)
	return true
end

local function Tick(_, elapsed)
	if glide then GlideStep(elapsed) else Animate(elapsed) end
	PressMove()
	PadMove(elapsed)
	-- (the quests' zones are worked out once the glide is over: every frame of it goes to the maps)
	if not glide then ns.AtlasZonesUpdate() end
	followedAt = followedAt + elapsed
	if followedAt >= FOLLOW_EVERY then
		followedAt = 0
		ns.AtlasFollow()
	end
end

-- The window ------------------------------------------------------------------------------------------------------

-- Its first size: most of the screen, up to the greatest; what the player drew it to is kept in Db().w and .h.
local function StartingSize()
	local screenWide, screenTall = UIParent:GetWidth(), UIParent:GetHeight()
	return math.max(WIDTH_LEAST, math.min(WIDTH_MOST, screenWide * SCREEN_SHARE)), math.max(HEIGHT_LEAST, math.min(HEIGHT_MOST, screenTall * SCREEN_SHARE))
end

local function Build(self)
	window = self
	local margin = self.margin
	ui = { margin = margin, title = self.title, pins = {}, rows = {} }
	local clip = CreateFrame("Frame", nil, window)
	clip:SetClipsChildren(true)
	clip:EnableMouse(true)
	clip:EnableMouseWheel(true)
	ui.clip = clip
	local ground = clip:CreateTexture(nil, "BACKGROUND", nil, -8)
	ground:SetAllPoints()
	ground:SetColorTexture(unpack(ns.DEEP))
	-- (the game look: a quiet grey edge around the map, no golden one)
	if Skin.GameWindows() then
		Skin.Edges(clip, Skin.RGB("muted", 0.3))
	else
		Skin.Edges(clip, GOLD[1], GOLD[2], GOLD[3], 0.16)
	end
	ui.world = CreateFrame("Frame", nil, clip)
	ui.world:SetSize(1, 1)
	ui.overlay = CreateFrame("Frame", nil, clip)
	ui.overlay:SetAllPoints()
	ui.overlay:SetFrameLevel(ui.world:GetFrameLevel() + 10)
	ui.backdrop = ui.world:CreateTexture(nil, "BACKGROUND", nil, -7)
	ui.backdrop:SetAllPoints()
	tiles = CreateTexturePool(ui.world, "BACKGROUND", 0)
	land = CreateTexturePool(ui.world, "BORDER", 0)
	canvas = { frame = ui.world, tiles = tiles, land = land, backdrop = ui.backdrop }
	-- (the map just left, over the new one while it fades, under the pins)
	ui.ghost = CreateFrame("Frame", nil, clip)
	ui.ghost:SetSize(1, 1)
	ui.ghost:SetFrameLevel(ui.overlay:GetFrameLevel() - 1)
	ui.ghost:Hide()
	local ghostGround = ui.ghost:CreateTexture(nil, "BACKGROUND", nil, -7)
	ghostGround:SetAllPoints()
	ghost = { frame = ui.ghost, tiles = CreateTexturePool(ui.ghost, "BACKGROUND", 0), land = CreateTexturePool(ui.ghost, "BORDER", 0),
		backdrop = ghostGround }
	-- (a dungeon's or a cave's floors, one button each, over the map's top left corner: DrawFloors; on the window, not the
	-- map, so that a controller reaches them, the map's own pieces being left to its cursor)
	ui.floors = CreateFrame("Frame", nil, window)
	-- (over the map's marks, under the search's finds)
	ui.floors:SetFrameLevel(ui.overlay:GetFrameLevel() + 85)
	ui.floorButtons = {}
	clip:SetScript("OnMouseDown", PressDown)
	clip:SetScript("OnMouseUp", PressUp)
	clip:SetScript("OnMouseWheel", function(_, delta)
		local cx, cy = ns.AtlasCursor()
		Wheel(delta > 0 and 1 or -1, cx, cy)
	end)
	clip:SetScript("OnEnter", function() ui.overCanvas = true end)
	clip:SetScript("OnLeave", function() ui.overCanvas = false end)
	-- (a controller: the map has its cursor, the cross stays for the list and the buttons)
	clip.padIgnored = true
	window:SetScript("OnUpdate", Tick)
	ns.AtlasBuildContent(window, margin, Top(), RIGHT_COLUMN, STRIP)
	window:HookScript("OnShow", function() ns.AtlasListen(true) end)
	window:HookScript("OnHide", function()
		ns.AtlasListen(false)
		ns.AtlasHideSheet()
		-- (a creature's card beside it goes with it, and its habitat)
		ns.AtlasHabitat(nil)
		local bestiary = _G.WandererBestiary
		if type(bestiary) == "table" and bestiary.Hide then bestiary.Hide(window) end
		press = nil
		EndGlide()
		PadLeave()
		Db().map = map
	end)
end

-- The canvas, the panel and the strip for this size (the map's own pieces follow: Relayout).
local function Layout() Relayout() end

local function Create()
	-- (the left button: a note where the cursor stands, as Alt + click; its word is said by the cursor's own hint, and
	-- while the stick drives the cursor the list button chosen before says nothing of its own keys)
	local pad = { click = PadClick, right = PadRight, wheel = PadWheel, alt = PadNote, onNavigate = PadLeave,
		owns = function() return padOn end }
	local wide, tall = StartingSize()
	Skin.Window({ name = "WandererMapsAtlas", title = L.ATLAS, settings = "module:maps#MAPS_ATLAS", point = { "CENTER", UIParent, "CENTER", 0, 10 },
		save = "mapsAtlasPos", key = "atlas", width = wide, height = tall, minWidth = WIDTH_LEAST, minHeight = HEIGHT_LEAST,
		maxWidth = WIDTH_MOST + 500, maxHeight = HEIGHT_MOST + 300, pad = pad, Build = Build, Layout = Layout,
		-- (its size kept where it always was)
		size = { get = function() local db = Db() return db.w and { db.w, db.h } or nil end,
			set = function(w, h) Db().w, Db().h = w, h end } })
end

-- Opens it on a map (none: where you are), at a place of it if given.
function ns.AtlasShow(id, x, y)
	if not window then Create() end
	local wasShown = window:IsShown()
	-- (opened: the quest you follow chosen at once on its map)
	if not wasShown then ns.AtlasOfferPinned() end
	window:Show()
	if not wasShown then ns.AtlasZonesOpened() end
	-- (a window just opened may be read aloud as the game's quest text is)
	if not wasShown then W.ReadGesture() end
	local goal = id or (not wasShown and WhereYouAre()) or map or WhereYouAre()
	local drawn = goal and (goal ~= map or not wasShown) and ns.AtlasSetMap(goal)
	-- (no map at all yet, where you are has none: never a canvas without one)
	if not map then drawn = ns.AtlasSetMap(EASTERN_KINGDOMS) end
	Relayout()
	if x and y then ns.AtlasFocus(x, y, ZOOMS[3]) end
	-- (a new map has just read its pins: only its zones follow the size just given)
	if drawn and not (x and y) then ns.AtlasDrawZones() else ns.AtlasRefresh() end
end

-- The land drawn again (explored while the atlas is open), the zoom and the pan left as they are.
function ns.AtlasDrawLand()
	if window and map then DrawTiles() end
end

-- A key pressed: the map, or the journal of your quests beside it. The same key again closes it; the other one
-- only changes what the panel shows, as the game's two keys do on its one window.
function ns.AtlasToggle(view)
	view = view or "map"
	if window and window:IsShown() then
		if ns.AtlasPanelView() == view then return window:Hide() end
		return ns.AtlasSetPanel(view)
	end
	ns.AtlasShow()
	ns.AtlasSetPanel(view)
end

-- To the game's own map (it stays one click away; never in a fight, the game refuses it there).
function ns.AtlasToGameMap()
	if InCombatLockdown() then return W.Print(L.NOT_IN_FIGHT) end
	if window then window:Hide() end
	-- (a controller: the game's map is never asked for from here, it blocks the game's own actions. Already open behind
	-- this window, it is simply seen again; closed, the button is the game's own key, padBinding.)
	if U.UsingPad() then return end
	if ToggleWorldMap then pcall(ToggleWorldMap) end
end

-- The game's map key opens the atlas: for this session only, your key bindings stay as they are, and the key goes
-- back by itself when this is off.
local gameKeys
local TAKEN_KEYS = { TOGGLEWORLDMAP = "WANDERERMAPS_ATLAS", TOGGLEQUESTLOG = "WANDERERMAPS_JOURNAL" }

-- (Wanderer's Skin.TakeGameKeys sets the bindings; asked again when the settings change)
function ns.AtlasPlaceKey()
	if not gameKeys then
		gameKeys = Skin.TakeGameKeys({ key = "mapsAtlasKey", map = TAKEN_KEYS, wanted = function()
			local settings = ns.Settings()
			return settings and settings.enabled and settings.atlas and true or false
		end })
	end
	gameKeys.Apply()
end

BINDING_NAME_WANDERERMAPS_ATLAS = L.ATLAS
BINDING_NAME_WANDERERMAPS_JOURNAL = L.ATLAS_TAB_JOURNAL
local function PressKey(view)
	-- (nothing until the Maps module is set up; turned off, said as the command says it)
	if ns.ready then ns.AtlasAsked(view) end
end
function WandererMaps_Atlas() PressKey("map") end
function WandererMaps_Journal() PressKey("journal") end

-- The way to the atlas from the game's map: the controller's wheel opens that map, and the map key can't be heard
-- there. With a mouse the game's map gives way; with a controller it stays behind: closed from here, the game's
-- controller state would be written by an addon, and the game would then block its own actions.
local function FromGameMap()
	local id = WorldMapFrame.GetMapID and Clean(Safe(WorldMapFrame.GetMapID, WorldMapFrame))
	if not U.UsingPad() and not InCombatLockdown() and ToggleWorldMap then pcall(ToggleWorldMap) end
	ns.AtlasShow(id)
	ns.AtlasSetPanel("map")
end

-- The atlas's button on the game's map, over its pins (the kit's Skin.GameWindowButton). Made once at login, never
-- while the game's map is open: the controller interface watches what is made in it.
local gameMapButton
local function RefreshGameMapButton() if gameMapButton then gameMapButton.Refresh() end end
local function CreateGameMapButton()
	if gameMapButton or not WorldMapFrame then return end
	gameMapButton = Skin.GameWindowButton({ frame = function() return WorldMapFrame end, text = L.ATLAS, tip = L.ATLAS_BUTTON_DESC,
		onClick = FromGameMap, height = 22, point = { "BOTTOMLEFT", "BOTTOMLEFT", 8, 8 }, level = 1500,
		anchor = function(frame) return type(frame.ScrollContainer) == "table" and frame.ScrollContainer or frame end,
		shown = function()
			local settings = ns.Settings()
			return settings and settings.enabled and settings.atlas and true or false
		end })
	ns.atlasGameMapButton = gameMapButton.Button()
end

function ns.InitAtlas()
	CreateGameMapButton()
	-- (a controller asking for the game's map by its own key, from the atlas: the atlas gives way)
	if WorldMapFrame and WorldMapFrame.HookScript then
		WorldMapFrame:HookScript("OnShow", function()
			if U.UsingPad() and window and window:IsShown() then window:Hide() end
		end)
	end
	-- (the controller's wheel: the atlas in front of the game's map, when it takes the map's key)
	Skin.PadStandIn({ micro = _G.QuestLogMicroButton, binding = "TOGGLEWORLDMAP",
		wanted = function()
			local settings = ns.Settings()
			return settings and settings.enabled and settings.atlas
		end,
		game = function() return _G.WorldMapFrame end,
		open = function()
			ns.AtlasShow()
			ns.AtlasSetPanel("map")
		end,
		window = function() return window end })
	-- (the game asked ahead of time, softly, while the atlas is closed)
	ns.AtlasAdvanceStart()
	ns.AtlasPlaceKey()
	ns.OnChanged(function()
		RefreshGameMapButton()
		ns.AtlasPlaceKey()
		local settings = ns.Settings()
		if window and window:IsShown() then
			if settings and settings.enabled then ns.AtlasRefresh() else window:Hide() end
		end
	end)
end

-- The diagnostic: what this client really gives the atlas (/wmaps atlas), in the saved variables.
function ns.AtlasDump()
	local here = Clean(Safe(C_Map.GetBestMapForUnit, "player"))
	local out = { time = time(), here = here, fight = InCombatLockdown() and true or false, map = map, zoom = zoom, api = {} }
	for _, name in ipairs({ "GetMapArtLayers", "GetMapArtLayerTextures", "GetMapInfoAtPosition", "GetMapChildrenInfo", "GetPlayerMapPosition", "GetMapRectOnMap" }) do
		out.api[name] = C_Map[name] ~= nil
	end
	out.questsOnMap = C_QuestLog and C_QuestLog.GetQuestsOnMap ~= nil or false
	out.position = here and Clean(Safe(C_Map.GetPlayerMapPosition, here, "player")) ~= nil or false
	out.facing = Clean(Safe(GetPlayerFacing)) ~= nil
	local layers = here and Safe(C_Map.GetMapArtLayers, here)
	local layer = type(layers) == "table" and layers[1]
	if layer then out.layer = { wide = Clean(layer.layerWidth), tall = Clean(layer.layerHeight), tile = Clean(layer.tileWidth) } end
	local files = here and Safe(C_Map.GetMapArtLayerTextures, here, 1)
	out.files = type(files) == "table" and #files or 0
	ns.AtlasDumpContent(out)
	if ns.Underground then ns.Underground.Dump(out) end
	ns.DB().atlasDump = out
	return out
end
