local _, ns = ...

-- The classes' round signs, the stone ground of a banner. (The pictures of the places: the core, Skin.PlaceArt.)

local W = Wanderer
local U = W and W.Util
local Skin = W and W.Skin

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
