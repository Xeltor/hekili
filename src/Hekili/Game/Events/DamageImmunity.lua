-- A damage refusal can be specific to the spell or to a temporary phase. Keep evidence for one spawn and retry.
local _, ns = ...
local VS, I = ns.VirtualState, ns.VirtualStateInternal
local A, U, T = I.ab, I.Units, I.Tickets
local RETRY = 12
local byKey, byAbility, observedSchools = {}, {}, {}
local records, recordGUID = {}, {}

local function clear(unit)
    recordGUID[unit] = false
    for _, record in pairs(records[unit]) do
        record.source, record.refusedAt, record.schoolAt, record.hitAt = false, -math.huge, -math.huge, -math.huge
    end
end

for unit = 1, U.UNIT_CAP do
    records[unit] = {}
    for school in pairs(T.SCHOOL_IX) do
        records[unit][school] = {}
    end
    clear(unit)
end

-- Keep short history through ordinary swaps, including when a registry slot is released but still has its GUID.
U.OnGone(function(unit, _, why)
    if why == U.DEAD or why == U.RESET then
        clear(unit)
    end
end)

I.OnBuild(function(def)
    byKey, byAbility, observedSchools = {}, {}, {}
    for a, ability in ipairs(def.abilities) do
        local mode = ability.damageImmunity
        local school = ability.damageImmunitySchool and def.school[ability.damageImmunitySchool] or A.school[a]
        if T.SCHOOL_IX[school] and (mode == "target" or mode == "area") then
            local rule = { school = school, source = ability.key, area = mode == "area" }
            byKey[ability.key] = rule
            if mode == "target" then
                byAbility[a] = rule
                observedSchools[school] = true
            end
        end
    end
end)

local function recordFor(unit, guid, school)
    if recordGUID[unit] ~= guid then
        clear(unit)
        recordGUID[unit] = guid
    end
    return records[unit][school]
end

-- Rows supplies a uniquely matched, settled cast. Its school must also be present on the observed event.
function I.ObserveDamageImmunity(ability, unit, guid, school, t)
    local rule = byAbility[ability]
    if not rule or rule.school ~= school or not U.Alive(unit) or guid:find("Creature-", 1, true) ~= 1 then
        return
    end
    local record = recordFor(unit, guid, school)
    if t <= record.hitAt or t < record.refusedAt then
        return
    end
    local sameSpell = record.source == rule.source
    local spellActive, schoolActive = t < record.refusedAt + RETRY, t < record.schoolAt + RETRY
    if not sameSpell and spellActive and record.refusedAt > record.hitAt then
        -- Two distinct spells in this school came back immune with no observed hit between them.
        record.schoolAt = t
    end
    if not schoolActive and (not sameSpell or not spellActive) then
        I.Fact()
    end
    record.source, record.refusedAt = rule.source, t
end

U.OnRow(function(t, guid, unit, action, flag, amount, school)
    if action ~= "WOUND" or not observedSchools[school] then
        return
    end
    local landed = type(amount) == "number" and amount > 0 or amount == nil and flag == "CRITICAL"
    if not landed then
        return
    end
    -- Same-school damage from anyone rules out school immunity, but a specific spell may still be immune.
    local record = recordFor(unit, guid, school)
    if t >= record.schoolAt and t < record.schoolAt + RETRY then
        record.schoolAt = -math.huge
        I.Fact()
    end
    record.hitAt = math.max(record.hitAt, t)
end)

function VS.DamageImmunity(key, t, guid, singleEnemy)
    local rule = byKey[key]
    if not rule or (rule.area and not singleEnemy) then
        return
    end
    local unit = guid == nil and U.Uid(1) or U.Find(guid)
    if not U.Alive(unit) or recordGUID[unit] ~= U.GUID(unit) then
        return
    end
    local record = records[unit][rule.school]
    if t < record.schoolAt + RETRY then
        return "immune damage school"
    elseif not rule.area and record.source == rule.source and t < record.refusedAt + RETRY then
        return "immune spell"
    end
end
