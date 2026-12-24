local _, ns = ...
local L = ns.L

-- The pieces of the last look at the whole auction house (Gear.lua), for the family's gear sources (Wanderer's
-- GearSources.lua): their price, when it was seen, the page that buys them. Nothing is asked of the auction house here.

local W = Wanderer
local U = W and W.Util

local function Actions(piece)
	if ns.AtAuction() then
		return { { text = L.NEXT_OPEN, tip = L.NEXT_OPEN_DESC, run = function() if ns.IsShown() then ns.Open("gear") else ns.UseWanderer("gear") end end } }
	end
	-- (a piece "of the Bear" is not the same item as another suffix: the list, by item, would buy any of them)
	local fields = U.ItemFields(piece.link)
	if fields and (tonumber(fields[7]) or 0) ~= 0 then return {} end
	return { { text = L.NEXT_LIST, tip = L.NEXT_LIST_DESC, run = function() ns.AddToShopping(piece.id, 1) end } }
end

local function Offers()
	if not ns.On() then return nil end
	local list, pieces, at = {}, ns.GearLastLook()
	if not pieces then return list, L.NEXT_NEVER end
	local money, seen = U.Money(), U.AgoWords(time() - at)
	-- (said of the pieces shown: how many you can pay, the cheapest)
	local function Say(offers)
		local least = math.huge
		for _, offer in ipairs(offers) do least = math.min(least, offer.price) end
		return U.Plural(#offers, L.NEXT_OUTING_ONE, L.NEXT_OUTING), L.NEXT_CHEAPEST:format(U.Coins(least))
	end
	local outing = { key = "auction", name = L.AUCTION_HOUSE, say = Say, open = ns.AtAuction() and function() ns.UseWanderer("gear") end or nil }
	for _, piece in ipairs(pieces) do
		local short = piece.buyout - money
		local note = short > 0 and L.MONEY_SHORT:format(U.Coins(piece.buyout), U.Coins(short)) or L.NEXT_PRICE:format(U.Coins(piece.buyout), seen)
		list[#list + 1] = { item = piece.link, from = L.AUCTION_HOUSE, note = note, later = short > 0, price = piece.buyout,
			outing = short <= 0 and outing or nil, actions = function() return Actions(piece) end }
	end
	return list, L.NEXT_LOOK:format(seen)
end

function ns.InitGearOffers() W.RegisterGearSource("auction", { addon = W.ModuleName("auction"), offers = Offers }) end
