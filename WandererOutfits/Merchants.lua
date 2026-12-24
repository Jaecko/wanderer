local _, ns = ...
local L = ns.L

-- The gear merchants sell (Wanderer's list, and the merchants MerchantData.lua adds to it), as one of the family's gear sources (Wanderer's GearSources.lua): for each piece your
-- class compares, the nearest merchant of your side who has it, its price, the standing it asks.

local W = Wanderer
local U = W and W.Util
local Clean = U and U.Clean

-- What it costs, what you lack for it: the words, and true when it cannot be yours now.
local function Price(row, money)
	if row.swap then
		local words, short = {}, false
		for index = 1, #row.swap, 2 do
			local id, count = row.swap[index], row.swap[index + 1]
			local have = U.ItemCount(id) or 0
			words[#words + 1] = L.NEXT_SWAP:format(math.min(have, count), count, U.ItemName(id) or "...")
			short = short or have < count
		end
		return table.concat(words, ", "), short
	end
	if row[1] > money then return L.MONEY_SHORT:format(U.Coins(row[1]), U.Coins(row[1] - money)), true end
	return U.Coins(row[1]), false
end

local function Offers()
	if not ns.On() then return nil end
	local list = {}
	local money = U.Money()
	local here = U.Stand()
	local goods, places = W.MerchantGoods()
	for id, row in pairs(goods) do
		local seller = W.GearFits(id) and U.Nearest(row, 2, places, here)
		if seller then
			local note, later = Price(row, money)
			if row.rep then
				local name, standing = U.Faction(row.rep[1])
				if (standing or 0) < row.rep[2] then
					local asked = Clean(rawget(_G, "FACTION_STANDING_LABEL" .. row.rep[2])) or "?"
					note, later = L.STANDING_WITH:format(asked, name or "?") .. " · " .. note, true
				end
			end
			if row.few then note = note .. ", " .. L.NEXT_FEW end
			local place = U.MapName(seller[1], seller[2], seller[3]) or "?"
			list[#list + 1] = { item = id, from = L.NEXT_MERCHANT:format(place), note = note, later = later, price = row[1], site = { key = "map:" .. place, name = place }, actions = function()
				return { { text = L.NEXT_GO, tip = L.NEXT_GO_DESC, run = function()
					if not U.Go(seller[1], seller[2], seller[3], L.NEXT_MERCHANT:format(place)) then W.Print(L.NEXT_NO_WAY) end
				end } }
			end }
		end
	end
	return list
end

function ns.InitMerchants()
	W.AddMerchants(ns.SOLD, ns.MERCHANTS)
	W.RegisterGearSource("merchant", { addon = W.ModuleName("outfits"), offers = Offers })
end
