-- Your gear kept in a file, to be studied later: at each change, what you wear, your level, your talents, your
-- characteristics and what strengthens you then. Nothing to do, nothing shown. The game writes it when you log out or
-- reload: WTF\Account\...\<character>\SavedVariables\WandererOutfits.lua, under WandererOutfitsGear.
local _, ns = ...

local W = Wanderer
local U = W and W.Util
local Safe, Clean = U and U.Safe, U and U.Clean

local SETTLE = 3 -- seconds without a change before it is written (an outfit goes on piece by piece)
local MOST = 300 -- records kept, the ones worn the longest ago let go first
local SLOTS = { "head", "neck", "shoulder", "shirt", "chest", "waist", "legs", "feet", "wrist", "hands", "finger1", "finger2",
	"trinket1", "trinket2", "back", "main_hand", "off_hand", "ranged", "tabard" }
local SCHOOLS = { "physical", "holy", "fire", "nature", "frost", "shadow", "arcane" }
local ATTRIBUTES = { "strength", "agility", "stamina", "intellect", "spirit" }

local function Number(value)
	value = tonumber(Clean(value))
	return value and math.floor(value * 100 + 0.5) / 100 or nil
end

local function Sum(...)
	local total
	for index = 1, select("#", ...) do
		local value = Number((select(index, ...)))
		if value then total = (total or 0) + value end
	end
	return total
end

-- What you wear: slot -> { id, name, level, item (the game's own line: enchantment, gems, suffix) }, and its mark.
local function Gear()
	local gear, mark = {}, {}
	for slot, name in ipairs(SLOTS) do
		local link = Clean(Safe(GetInventoryItemLink, "player", slot))
		if link then
			local item = link:match("item:[%-%d:]+")
			gear[name] = { id = U.ItemID(link), name = U.LinkName(link), level = Number(U.ItemLevel(link)), item = item }
			mark[#mark + 1] = name .. "=" .. tostring(item)
		end
	end
	return gear, table.concat(mark, " ")
end

-- Your talents: the points of the three branches, and each one taken as "spell:ranks".
local function Talents()
	local tree = W.TalentTree()
	if not tree then return nil, "" end
	local points, taken = { 0, 0, 0 }, {}
	for _, node in ipairs(tree.nodes) do
		if node.ranks > 0 then
			points[node.branch] = points[node.branch] + node.ranks
			taken[#taken + 1] = (node.spell or node.id) .. ":" .. node.ranks
		end
	end
	table.sort(taken)
	local words = table.concat(taken, " ")
	return { points = table.concat(points, "/"), taken = words }, words
end

-- Your characteristics, the game's own numbers (what it does not tell is left out).
local function Stats()
	local stats = { health = Number(Safe(UnitHealthMax, "player")), mana = Number(Safe(UnitPowerMax, "player", 0)),
		attack_power = Sum(Safe(_G.UnitAttackPower, "player")), ranged_attack_power = Sum(Safe(_G.UnitRangedAttackPower, "player")),
		crit = Number(Safe(_G.GetCritChance)), ranged_crit = Number(Safe(_G.GetRangedCritChance)),
		hit = Number(Safe(_G.GetHitModifier)), spell_hit = Number(Safe(_G.GetSpellHitModifier)),
		hit_rating_bonus = Number(Safe(_G.GetCombatRatingBonus, _G.CR_HIT_MELEE)),
		haste_rating_bonus = Number(Safe(_G.GetCombatRatingBonus, _G.CR_HASTE_MELEE)),
		healing = Number(Safe(_G.GetSpellBonusHealing)), dodge = Number(Safe(_G.GetDodgeChance)),
		parry = Number(Safe(_G.GetParryChance)), block = Number(Safe(_G.GetBlockChance)) }
	for index, name in ipairs(ATTRIBUTES) do stats[name] = Number((select(2, Safe(_G.UnitStat, "player", index)))) end
	stats.armor = Number((select(2, Safe(_G.UnitArmor, "player"))))
	for index = 2, #SCHOOLS do
		stats["spell_damage_" .. SCHOOLS[index]] = Number(Safe(_G.GetSpellBonusDamage, index))
		stats["spell_crit_" .. SCHOOLS[index]] = Number(Safe(_G.GetSpellCritChance, index))
		stats["resist_" .. SCHOOLS[index]] = Number((select(2, Safe(_G.UnitResistance, "player", index - 1))))
	end
	local resting, casting = Safe(_G.GetManaRegen)
	stats.mana_regen, stats.mana_regen_casting = Number(resting), Number(casting)
	local low, high, offLow, offHigh = Safe(_G.UnitDamage, "player")
	local speed, offSpeed = Safe(_G.UnitAttackSpeed, "player")
	stats.main_hand_low, stats.main_hand_high, stats.main_hand_speed = Number(low), Number(high), Number(speed)
	if Number(offSpeed) then stats.off_hand_low, stats.off_hand_high, stats.off_hand_speed = Number(offLow), Number(offHigh), Number(offSpeed) end
	local rangedSpeed, rangedLow, rangedHigh = Safe(_G.UnitRangedDamage, "player")
	if (Number(rangedSpeed) or 0) > 0 then
		stats.ranged_low, stats.ranged_high, stats.ranged_speed = Number(rangedLow), Number(rangedHigh), Number(rangedSpeed)
	end
	return stats
end

-- What strengthens you at that moment (it is counted in the characteristics): "spell:name".
local function Buffs()
	local get = C_UnitAuras and C_UnitAuras.GetAuraDataByIndex
	local buffs = {}
	for index = 1, get and 40 or 0 do
		local aura = Safe(get, "player", index, "HELPFUL")
		if type(aura) ~= "table" then break end
		local id, name = Clean(aura.spellId), Clean(aura.name)
		if id or name then buffs[#buffs + 1] = tostring(id or "?") .. ":" .. tostring(name or "?") end
	end
	return buffs
end

-- One record for each gear, level and talents: worn again, the same one, its numbers and its date read anew. The last
-- in the list is what you wear.
local function Record()
	if not (ns.On() and ns.Settings().gearLog) or U.HasFishingPole() then return end
	-- (in a fight the game hides your numbers: once it is over)
	if InCombatLockdown() then return U.AfterFight("outfits gear log", Record) end
	local gear, worn = Gear()
	if not next(gear) then return end
	local level = Number(Safe(UnitLevel, "player"))
	local talents, taken = Talents()
	local key = tostring(level) .. " | " .. worn .. " | " .. taken
	WandererOutfitsGear = type(WandererOutfitsGear) == "table" and WandererOutfitsGear or {}
	local log = WandererOutfitsGear
	if type(log.records) ~= "table" then log.records = {} end
	local _, class = Safe(UnitClass, "player")
	local _, race = Safe(UnitRace, "player")
	log.name, log.realm = Clean(Safe(UnitName, "player")), Clean(Safe(GetRealmName))
	log.class, log.race = Clean(class), Clean(race)
	local now = date("%Y-%m-%d %H:%M:%S")
	local first = now
	for index = #log.records, 1, -1 do
		if log.records[index].key == key then first = table.remove(log.records, index).first or now end
	end
	log.records[#log.records + 1] = { key = key, first = first, last = now, level = level, talents = talents, gear = gear,
		stats = Stats(), buffs = Buffs() }
	while #log.records > MOST do table.remove(log.records, 1) end
end

local asked = 0
function ns.AskGearLog()
	asked = asked + 1
	local mine = asked
	C_Timer.After(SETTLE, function() if mine == asked then Record() end end)
end

function ns.InitGearLog()
	local watcher = CreateFrame("Frame")
	watcher:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
	watcher:RegisterEvent("PLAYER_ENTERING_WORLD")
	watcher:SetScript("OnEvent", ns.AskGearLog)
	ns.AskGearLog()
end
