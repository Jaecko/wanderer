local _, ns = ...

-- The pictures of the places: each dungeon's and raid's own loading screen, the one the game shows on the way in
-- (Map.db2 LoadingScreenID, then LoadingScreens.db2, Forever 1.60.1). The game's activity gives the place's map;
-- a place without a picture of its own (a zone, a continent's plain screen, a place added later) takes the game's
-- picture of its category, the one its group window shows (LFGLISTING_CATEGORY_TEXTURES), else a quiet ground.
-- A picture the game does not load is never left as a square of color: the category's takes its place.

local W = Wanderer
local U = W and W.Util
local Safe, Clean = U and U.Safe, U and U.Clean
local Skin = W and W.Skin

local OLD, WIDE = 4 / 3, 16 / 9 -- (the old screens; the newer, wider ones)

-- map -> { file, width / height }
local SCREENS = {
	[33] = { 131869, OLD }, [34] = { 131870, OLD }, [36] = { 131833, OLD }, [43] = { 131882, OLD }, [47] = { 131865, OLD },
	[48] = { 131823, OLD }, [70] = { 131876, OLD }, [90] = { 131841, OLD }, [109] = { 131872, OLD }, [129] = { 131864, OLD },
	[189] = { 131852, OLD }, [209] = { 131885, OLD }, [229] = { 131825, OLD }, [230] = { 131824, OLD }, [249] = { 131863, OLD },
	[289] = { 131868, OLD }, [309] = { 131886, OLD }, [329] = { 131871, OLD }, [349] = { 131850, OLD }, [389] = { 131862, OLD },
	[409] = { 131851, OLD }, [429] = { 131835, OLD }, [469] = { 131827, OLD }, [509] = { 131818, OLD }, [531] = { 131819, OLD },
	[533] = { 131854, OLD }, [2921] = { 131854, OLD }, [2807] = { 131866, OLD },
	[2784] = { 6213069, OLD }, [2789] = { 6213071, OLD }, [2791] = { 6213070, OLD }, [2804] = { 6650900, OLD },
	[2832] = { 6730949, OLD }, [2856] = { 6422642, OLD }, [2875] = { 6514589, OLD },
	[2959] = { 7963775, WIDE }, [2998] = { 7963777, WIDE }, [2999] = { 7963782, WIDE }, [3065] = { 7963781, WIDE },
	[2970] = { 7963741, WIDE }, [2974] = { 7963784, WIDE }, [2981] = { 7963778, WIDE }, [2994] = { 7963734, WIDE }, [3001] = { 7963783, WIDE },
	[3039] = { 7963780, WIDE }, [3052] = { 7963774, WIDE },
}

-- The game's own pictures of its categories (its window's), when it does not say them itself.
local CATEGORY_ART = { [2] = "groupfinder-button-dungeons", [114] = "groupfinder-button-raids-warlords", [116] = "groupfinder-button-questing" }

-- An atlas on a texture when the game has it (true then).
function ns.SetAtlas(texture, name)
	if not U.HasAtlas(name) then return false end
	texture:SetTexCoord(0, 1, 0, 1)
	texture:SetAtlas(name)
	return true
end

-- A class's round sign on a texture (true then): the game's class crest, else its old class circles, else the class
-- icon of its group window. Nothing else is drawn in its place.
function ns.ClassArt(texture, class)
	if type(class) ~= "string" then return false end
	texture:SetDesaturated(false)
	return Skin.ClassIcon(texture, class) or ns.SetAtlas(texture, "groupfinder-icon-class-" .. class:lower())
end

-- A tiled ground of the game's (stone) on a texture, when the game loads it (true then); hidden otherwise.
local STONE = "Interface\\FrameGeneral\\UI-Background-Rock"
function ns.Stone(texture, alpha)
	local ok, loaded = pcall(texture.SetTexture, texture, STONE, "REPEAT", "REPEAT")
	if not ok or loaded == false then
		texture:Hide()
		return false
	end
	if texture.SetHorizTile then texture:SetHorizTile(true) end
	if texture.SetVertTile then texture:SetVertTile(true) end
	texture:SetVertexColor(0.55, 0.5, 0.45)
	texture:SetAlpha(alpha or 0.3)
	texture:Show()
	return true
end

-- A loading screen's part kept, top to bottom: the game's logo (top) and the loading bar's ground (bottom) out.
local CUT_TOP, CUT_BOTTOM = 0.22, 0.92

-- That part cut to the frame's shape (aspect: width / height), from its middle, never stretched.
local function Crop(texture, art, aspect)
	local part = CUT_BOTTOM - CUT_TOP
	art = art / part
	if art > aspect then
		local keep = aspect / art
		texture:SetTexCoord((1 - keep) / 2, (1 + keep) / 2, CUT_TOP, CUT_BOTTOM)
	else
		local keep = part * art / aspect
		local middle = (CUT_TOP + CUT_BOTTOM) / 2
		texture:SetTexCoord(0, 1, middle - keep / 2, middle + keep / 2)
	end
end

-- A place's picture on a texture (aspect: the frame's width / height). "screen", "category" or false (none: the
-- caller's quiet ground shows).
function ns.PlaceArt(texture, activity, aspect)
	texture:SetDesaturated(false)
	local screen = activity and activity.map and SCREENS[activity.map]
	if screen then
		-- (a file the game cannot load answers false: its category's picture then)
		local ok, loaded = pcall(texture.SetTexture, texture, screen[1])
		if ok and loaded ~= false then
			Crop(texture, screen[2], aspect or 1.6)
			texture:Show()
			return "screen"
		end
	end
	local category = activity and activity.category
	local fromGame = rawget(_G, "LFGLISTING_CATEGORY_TEXTURES")
	local atlas = type(fromGame) == "table" and category and Clean(fromGame[category]) or nil
	if type(atlas) ~= "string" or not U.HasAtlas(atlas) then atlas = CATEGORY_ART[category] end
	if U.HasAtlas(atlas) then
		-- (the category's picture is a wide band: its middle cut to the frame, never stretched)
		local info = Safe(C_Texture.GetAtlasInfo, atlas)
		if type(info) ~= "table" or U.IsSecret(info) then info = {} end
		local file = Clean(info.file) or Clean(info.filename)
		local left, right = tonumber(Clean(info.leftTexCoord)), tonumber(Clean(info.rightTexCoord))
		local top, bottom = tonumber(Clean(info.topTexCoord)), tonumber(Clean(info.bottomTexCoord))
		local width, height = tonumber(Clean(info.width)), tonumber(Clean(info.height))
		if file and left and right and top and bottom and width and height and width > 0 and height > 0 then
			texture:SetTexture(file)
			local art, frame = width / height, aspect or 1.6
			if art > frame then
				local keep = (right - left) * frame / art
				local middle = (left + right) / 2
				texture:SetTexCoord(middle - keep / 2, middle + keep / 2, top, bottom)
			else
				local keep = (bottom - top) * art / frame
				local middle = (top + bottom) / 2
				texture:SetTexCoord(left, right, middle - keep / 2, middle + keep / 2)
			end
		else
			ns.SetAtlas(texture, atlas)
		end
		texture:Show()
		return "category"
	end
	texture:Hide()
	return false
end
