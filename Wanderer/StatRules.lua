local _, ns = ...

-- How the characteristics feed one another, the classic rules: strength and agility into attack power, agility into
-- armor, critical strike and dodge, stamina into health, intellect into mana and critical strike with spells, spirit
-- into mana regained. Those that change with the level are known at level 60 only: below, they are left out (never a
-- guessed figure). One table for the family: the calculated weights (StatModel.lua) and Training's characteristics
-- beside the talents read it.

local Rules = {}
ns.StatRules = Rules

local LAST_LEVEL = 60
local HEALTH_PER_STAMINA, MANA_PER_INTELLECT, FIRST_POINTS = 10, 15, 20
local ARMOR_PER_AGILITY = 2

-- Per class: attack power for a point of strength (strAp) or agility (agiAp; formAgiAp in the druid's cat form), ranged
-- attack power for a point of agility (agiRap), and at level 60 the agility for 1 % of critical strike (agiCrit) and of
-- dodge (agiDodge), the intellect for 1 % of critical strike with spells (intCrit); spirit's mana every two seconds out
-- of a cast: base + spirit / spiRegen.
Rules.CLASSES = {
	WARRIOR = { strAp = 2, agiAp = 0, agiRap = 1, agiCrit = 20, agiDodge = 20 },
	PALADIN = { strAp = 2, agiAp = 0, agiCrit = 20, agiDodge = 20, intCrit = 54, spiRegen = 5 },
	SHAMAN = { strAp = 2, agiAp = 0, agiCrit = 20, agiDodge = 20, intCrit = 59.2, spiRegen = 5 },
	ROGUE = { strAp = 1, agiAp = 1, agiRap = 1, agiCrit = 29, agiDodge = 14.5 },
	HUNTER = { strAp = 1, agiAp = 1, agiRap = 2, agiCrit = 53, agiDodge = 26.5, spiRegen = 5 },
	DRUID = { strAp = 2, agiAp = 0, formAgiAp = 1, agiCrit = 20, agiDodge = 20, intCrit = 60, spiRegen = 5 },
	MAGE = { strAp = 1, agiAp = 0, agiCrit = 20, agiDodge = 20, intCrit = 59.5, spiRegen = 4 },
	PRIEST = { strAp = 1, agiAp = 0, agiCrit = 20, agiDodge = 20, intCrit = 59.2, spiRegen = 4 },
	WARLOCK = { strAp = 1, agiAp = 0, agiCrit = 20, agiDodge = 20, intCrit = 60.6, spiRegen = 5 },
}

-- (the first twenty points of stamina and intellect give one each, the next ones the full rate)
local function Pool(points, rate)
	points = math.max(0, points or 0)
	return math.min(points, FIRST_POINTS) + math.max(0, points - FIRST_POINTS) * rate
end

-- What a change of the five main characteristics makes of the others.
-- now: the main ones as they are ({ str, agi, sta, int, spi }), change: how much each one moves (the same keys),
-- opts: { level, cat (in the cat form), mana (the character uses mana) }.
-- Gives { ap, rap, armor, crit, dodge, health, mana, spellCrit, regen (per second) } (only those that move) and
-- whether some were left out for the level (true: known at level 60 only).
function Rules.Derive(class, now, change, opts)
	local rule = Rules.CLASSES[class or ""]
	local out, partial = {}, false
	if not rule then return out, false end
	opts = opts or {}
	now, change = now or {}, change or {}
	local atLast = (opts.level or 0) >= LAST_LEVEL
	local function Add(key, value)
		if value and value ~= 0 then out[key] = (out[key] or 0) + value end
	end
	local str, agi, sta, int, spi = change.str or 0, change.agi or 0, change.sta or 0, change.int or 0, change.spi or 0
	Add("ap", str * rule.strAp + agi * ((opts.cat and rule.formAgiAp) or rule.agiAp or 0))
	Add("rap", agi * (rule.agiRap or 0))
	Add("armor", agi * ARMOR_PER_AGILITY)
	if agi ~= 0 then
		if atLast then
			Add("crit", agi / rule.agiCrit)
			Add("dodge", agi / rule.agiDodge)
		else
			partial = true
		end
	end
	if sta ~= 0 and now.sta then Add("health", Pool(now.sta + sta, HEALTH_PER_STAMINA) - Pool(now.sta, HEALTH_PER_STAMINA)) end
	if opts.mana and int ~= 0 and now.int then
		Add("mana", Pool(now.int + int, MANA_PER_INTELLECT) - Pool(now.int, MANA_PER_INTELLECT))
		if rule.intCrit then
			if atLast then Add("spellCrit", int / rule.intCrit) else partial = true end
		end
	end
	-- (a tick every two seconds)
	if opts.mana and spi ~= 0 and rule.spiRegen then Add("regen", spi / rule.spiRegen / 2) end
	return out, partial
end
