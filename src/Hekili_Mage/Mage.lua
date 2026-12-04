-- Hekili_Mage/Mage.lua
-- The Forever Mage (Arcane, Fire and Frost, one spec a talent tree: Hekili:NewClass): the Mage kit with
-- Forever's spell data (ranks, costs, cooldowns, cast times and durations from the Forever DB2 at build 1.60.1.70338,
-- wowdb), mana under the five-second rule (`fsr`), the casts and the two channels (Arcane Missiles and Evocation:
-- `channeled`, `tick_time`), Arcane Blast's charges (each +175% to its own cost, a fraction of base mana), Missile
-- Barrage (Arcane Missiles free, in half the time), Heating Up's cheaper Pyroblast casts, Fingers of Frost's charges
-- spent by each damage cast, Frost Channeling's cheaper Frost casts, Fire Vulnerability's stacks from Scorch,
-- Evocation's mana, Presence of Mind, Arcane Power's +30% cost, Clearcasting as a charged cost modifier, Counterspell,
-- and the school lockouts (each spell refuses while an interrupt has its school locked out: Hekili_Shared's
-- locked_out_<school>), and the Frost kit (Winter's Chill, Cone of Cold, Ice Lance, Ice Barrier, Cold Snap, Blizzard,
-- Frost Nova, Ice Block). The priorities are the wowsims.com packs (Arcane, Fire, Frostfire as Fire's second by its
-- talents' points, and Frost; the abilities and auras below are what wowsims/forever's arcane.apl.json,
-- deepFire.apl.json, ffb.apl.json and frost.apl.json cast or read, and the Frost spells a Frost player presses).
-- Research: docs/research/2026-10-15-forever-mage/research.md.
-- From wowsims/forever's spell data, absent from the Forever DB2 at 70338 (ruling P6; in-game checks): Arcane Wrath
-- (1326079-1326082: ranks, levels, costs, 3.5 s cast, 6 s cooldown and its class mask), the talents' per-rank values
-- where the DB2 holds only the top rank's row (Improved Fireball, Improved Frostbolt, Wake of Fire, Improved Scorch).
-- The DB2 and wowsims's data disagree on Arcane Blast (DB2 2.5 s cast and 8 s charges; wowsims 1.5 s and 15 s from the
-- first charge, never refreshed). Ruling M9 (wowsims packs Task 12): wowsims's, which its exported log casts (1.5 s
-- unhasted; each charge run 15 s from the first) and whose data is the newer build (1.60.1.70450, hotfix 112887, against
-- the DB2's 70338); the in-game cast bar is the check.
-- Unmodelled: the procs' rolls (Missile Barrage, Heating Up, Clearcasting, Fingers of Frost: crits and procs are
-- unseen; the player aura walk reads them where plain), Combustion's crits, the DoTs and chills on the target (no
-- priority reads them), Master of Elements' refunds where no crit is seen (a seen crit refunds: `onCrit`), pushback.
-- Credits: Hekili (registration API and pack format). wowsims/forever (MIT, ui/specs/mage/dps/apls/*.apl.json and
-- sim/mage/) is the reference for the abilities and the charge, proc, Evocation and gem rules; no code is copied.

local Facade = Hekili.Client
local UnitClassBase = Facade.UnitClassBase
local L = Hekili:GetLocale("Hekili_Mage")

if UnitClassBase("player") ~= "MAGE" then
    return
end

local state = Hekili.State

-- The class kit and one spec a talent tree (ids the core's: Arcane 100081, Fire 100082, Frost 100083; the client's one
-- pseudo-spec, assumed 1485, only keys the legacy profile the core migrates). Icons: the DB2 talent tabs'. Each package is the spec's wowsims.com pack.
local spec = Hekili:NewClass("MAGE", {
    specs = {
        {
            key = "arcane",
            supportsLeveling = true,
            name = L["Arcane"],
            tree = 1,
            icon = 135932,
            role = "attack",
            ranged = true,
            package = "Arcane (wowsims.com)",
            settingsPage = true,
        },
        {
            key = "fire",
            name = L["Fire"],
            tree = 2,
            icon = 135810,
            role = "attack",
            ranged = true,
            package = "Fire (wowsims.com)",
            settingsPage = true,
        },
        {
            key = "frost",
            name = L["Frost"],
            tree = 3,
            icon = 135846,
            role = "attack",
            ranged = true,
            package = "Frost (wowsims.com)",
            settingsPage = true,
        },
    },
})
if not spec then
    return
end

-- Rank IDs, lowest first (the DB2's; Arcane Wrath wowsims's), each rank's mana cost, cast or channel time.
local ARCANE_BLAST = { 400574, 1239696, 1239697, 1239699, 1239700 } -- 15% of base mana a rank (PowerCostPct)
local ARCANE_MISSILES = { 5143, 5144, 5145, 8416, 8417, 10211, 10212, 25345 }
local ARCANE_MISSILES_COST = { 85, 140, 235, 320, 410, 500, 595, 655 }
local ARCANE_MISSILES_TIME = { 3, 4, 5, 5, 5, 5, 5, 5 }
local ARCANE_WRATH = { 1326079, 1326080, 1326081, 1326082 } -- Forever-only, wowsims's (levels 25, 36, 48, 60)
local ARCANE_WRATH_COST = { 140, 220, 305, 395 }
local FROSTBOLT = { 116, 205, 837, 7322, 8406, 8407, 8408, 10179, 10180, 10181, 25304 }
local FROSTBOLT_COST = { 25, 35, 50, 65, 100, 130, 160, 195, 225, 260, 290 }
local FROSTBOLT_CHILL = { 5, 6, 6, 7, 7, 8, 8, 9, 9, 9, 9 }
local FROSTBOLT_CAST = { 1.5, 1.8, 2.2, 2.6, 3, 3, 3, 3, 3, 3, 3 }
local FIREBALL = { 133, 143, 145, 3140, 8400, 8401, 8402, 10148, 10149, 10150, 10151, 25306 }
local FIREBALL_COST = { 30, 45, 65, 95, 140, 185, 220, 260, 305, 350, 395, 410 }
local FIREBALL_CAST = { 1.5, 2, 2.5, 3, 3.5, 3.5, 3.5, 3.5, 3.5, 3.5, 3.5, 3.5 }
local SCORCH = { 2948, 8444, 8445, 8446, 10205, 10206, 10207 }
local SCORCH_COST = { 50, 65, 80, 100, 115, 135, 150 }
local PYROBLAST = { 11366, 12505, 12522, 12523, 12524, 12525, 12526, 18809 }
local PYROBLAST_COST = { 125, 150, 195, 240, 285, 335, 385, 440 }
-- The trainer's family (8 s, on the GCD); the DB2's level-0 rune family (400616, 400618-400623: 15 s, off it) is no
-- Forever spell a Mage learns (research §0) and is not registered.
local FIRE_BLAST = { 2136, 2137, 2138, 8412, 8413, 10197, 10199 }
local FIRE_BLAST_COST = { 40, 75, 115, 165, 220, 280, 340 }
-- Lower end of the trainer-level damage roll, before spellpower, crits or resists (WoWSims's pinned spell data).
local FIRE_BLAST_MIN = { 24, 52, 90, 148, 215, 303, 402 }
local FROSTFIRE_BOLT = { 401502, 1237312, 1237313 }
local FROSTFIRE_BOLT_COST = { 205, 285, 370 }
-- Frost's (the DB2's ranks and costs; Ice Lance's and Ice Barrier's ladders as wowsims's spell data lists them).
local CONE_OF_COLD = { 120, 8492, 10159, 10160, 10161 }
local CONE_OF_COLD_COST = { 210, 290, 380, 465, 555 }
local ICE_LANCE = { 1312002, 400640, 1240044, 1240045, 1240046, 1240047 }
local ICE_LANCE_COST = { 45, 55, 70, 105, 120, 160 }
local ICE_BARRIER = { 11426, 13031, 13032, 13033 }
local ICE_BARRIER_COST = { 305, 360, 420, 480 }
local BLIZZARD = { 10, 6141, 8427, 10185, 10186, 10187 }
local BLIZZARD_COST = { 320, 520, 720, 935, 1160, 1400 }
local FROST_NOVA = { 122, 865, 6131, 10230 }
local FROST_NOVA_COST = { 55, 85, 115, 145 }
local ICE_BLOCK = { 11958 }
local ICE_BLOCK_COST = { 15 }

-- The talents' per-rank values (wowsims's data; the DB2 carries the top rank's on rank 1): Improved Fireball and
-- Improved Frostbolt -0.1 s cast a rank; Wake of Fire (11078, wowsims's Improved Fire Blast) -1 / -2 s Fire Blast
-- cooldown (the DB2's third rank, if Forever has one, as the second); Improved Scorch's Fire Vulnerability chance
-- 33 / 67 / 100%.
local WAKE_OF_FIRE = { 1, 2 }

local function rest(ids)
    local out = {}
    for i = 2, #ids do
        out[#out + 1] = ids[i]
    end
    return out
end

-- The highest known rank of a rank list, from the belief's spellbook: the same answer in the sim's `state`
-- environment and in a `now` handler's (event-facade spec §12a).
local knownRank = state.knownRank

local function knows(ids)
    return function()
        return knownRank(ids) > 0
    end
end

local function plain(value)
    if not Facade.issecretvalue(value) then
        return value
    end
end

local function mageInstance()
    local _, instance = Facade.IsInInstance()
    return plain(instance)
end

local function sustainedTarget(instance)
    return state.target.is_dummy or instance == "raid" or state.level >= 60 and (state.boss or state.target.is_boss)
end

local function attackableTarget(allowControl)
    return plain(Facade.UnitIsDeadOrGhost("player")) == false
        and plain(Facade.UnitExists("target")) == true
        and plain(Facade.UnitCanAttack("player", "target")) == true
        and plain(Facade.UnitIsDeadOrGhost("target")) == false
        and not state.mage_incapacitated
        and (allowControl or not state.mage_leveling_hold_cc)
end

local function attackableNPC(allowControl)
    return plain(Facade.UnitIsPlayer("target")) == false and attackableTarget(allowControl)
end

local function groupEngaged()
    return Facade.TargetInPlayerCombat() == true
end

spec:RegisterStateExpr("mage_leveling_damage", function()
    local instance = mageInstance()
    if instance ~= "none" and instance ~= "party" and instance ~= "scenario" then
        return false
    end
    if not attackableNPC() or sustainedTarget(instance) then
        return false
    end
    return groupEngaged()
        or instance == "none"
            and (state.combat == 0 or state.false_start > 0)
            and plain(Facade.UnitAffectingCombat("target")) == false
end)

spec:RegisterStateExpr("mage_leveling_sustained", function()
    local instance = mageInstance()
    -- This PvE guide leaves active player combat and battleground objectives on the regular Arcane priority.
    local playerTarget = plain(Facade.UnitIsPlayer("target"))
    if playerTarget == true or instance == "pvp" or instance == "arena" then
        return (instance == "none" or instance == "pvp" or instance == "arena")
            and playerTarget ~= nil
            and attackableTarget()
            and state.combat > 0
            and plain(Facade.UnitAffectingCombat("target")) == true
    end
    if instance ~= "none" and instance ~= "party" and instance ~= "raid" and instance ~= "scenario" then
        return false
    end
    if not attackableNPC() or not sustainedTarget(instance) then
        return false
    end
    if instance == "party" or instance == "scenario" then
        return target.is_dummy
            or groupEngaged()
            or state.encounter and plain(Facade.UnitAffectingCombat("target")) == true
    end
    return target.is_dummy
        or target.is_boss
        or groupEngaged()
        or instance == "raid" and state.combat > 0 and plain(Facade.UnitAffectingCombat("target")) == true
end)

spec:RegisterStateExpr("mage_leveling_opener", function()
    return time == 0 and not Facade.TargetPullInFlight() and state.mage_leveling_damage
end)

spec:RegisterStateExpr("mage_leveling_spell_in_range", function()
    if state.this_action == "frostbolt_rank_1" then
        return Facade.SpellRankInRange(116, "target") == true
    end
    return plain(Facade.C_Spell.IsSpellInRange(action[state.this_action].id, "target")) == true
end)

local damageSpells = {
    arcane = { "arcane_blast", "arcane_wrath", "arcane_missiles" },
    fire = { "fireball", "scorch", "pyroblast", "fire_blast" },
    frost = { "frostbolt", "ice_lance", "frost_blast" },
}
for school, spells in pairs(damageSpells) do
    spec:RegisterStateExpr("mage_" .. school .. "_damage_blocked", function()
        for _, spell in ipairs(spells) do
            if Facade.DamageImmunity(spell, now) then
                return true
            end
        end
        return false
    end)
end

spec:RegisterStateExpr("mage_immunity_fallback", function()
    return attackableNPC()
        and (not moving or action[state.this_action].cast == 0)
        and state.mage_leveling_spell_in_range
end)

spec:RegisterStateExpr("mage_leveling_slow", function()
    -- A pursuing enemy targeting the Mage is a reason to slow it. A caster at range or a mob on the tank is not.
    local speed = plain(Facade.GetUnitSpeed("target"))
    return target.is_targeting_player
        and type(speed) == "number"
        and speed > 0
        and debuff.casting.down
        and debuff.frostbolt_slow.down
        and not target.is_boss
end)

spec:RegisterStateExpr("mage_leveling_burst", function()
    local kind = plain(Facade.UnitClassification("target"))
    return time > 0 and (target.is_boss or kind == "elite" or kind == "rareelite") and not state.mage_leveling_finisher
end)

spec:RegisterStateExpr("mage_leveling_wrath_ready", function()
    return action.arcane_wrath.known
        and not action.arcane_wrath.disabled
        and state.cooldown.arcane_wrath.ready
        and not locked_out_arcane
        and not Facade.DamageImmunity("arcane_wrath", now)
        and state.mana.lo >= action.arcane_wrath.cost
        and plain(Facade.C_Spell.IsSpellInRange(ARCANE_WRATH[1], "target")) == true
end)

spec:RegisterStateExpr("mage_leveling_can_fish", function()
    return (talent.missile_barrage.enabled or talent.arcane_concentration.enabled)
        and action.arcane_missiles.known
        and not action.arcane_missiles.disabled
        and not locked_out_arcane
        and not Facade.DamageImmunity("arcane_missiles", now)
        and plain(Facade.C_Spell.IsSpellInRange(ARCANE_MISSILES[1], "target")) == true
end)

-- Both Shoot and the triggered Arcane Missiles (7268–25346) fly at 20 yd/s. Both range checks cap at 30 yd.
local finishWindow = 3
local min = math.min
-- Choose the first spell against the target's current death estimate. The GCD delays the
-- button, but it is not evidence that the target lost health or that a wand shot fired.
-- Later queue slots still use the remaining lifetime at their predicted cast time.
local function finishingLifetime()
    return state.index == 1 and state.target.real_ttd or state.target.time_to_die
end

local function projectileTravel()
    local _, upper = Facade.LibRangeCheck:GetRange("target")
    return min(upper or 30, 30) / 20
end

local function normalTargetHealthAtMost(threshold)
    if state.target.is_boss or plain(Facade.UnitClassification("target")) ~= "normal" then
        return false
    end
    local upper = Facade.TargetHealthUpperFraction()
    return upper ~= nil and upper > 0 and upper <= threshold
end

local function lowNormalTarget()
    return state.target.real_ttd == 3600 and normalTargetHealthAtMost(0.03)
end

do
    -- WoWSims ab0f00e4fc's minimum direct rolls at each spell's training level, rounded down.
    -- Count only the base damage of the first hit, before gear, talents or Fireball's DoT.
    local fireballMin = { 14, 26, 42, 64, 102, 131, 161, 204, 261, 327, 396, 424 }
    local frostboltMin = { 18, 27, 43, 66, 99, 128, 173, 234, 295, 371, 457 }
    local maxBoltDamage = math.max(fireballMin[#fireballMin], frostboltMin[#frostboltMin])
    local bolts = {}
    for rank, id in ipairs(FIREBALL) do
        bolts[id] = { damage = fireballMin[rank], family = FIREBALL, key = "fireball" }
    end
    for rank, id in ipairs(FROSTBOLT) do
        bolts[id] = { damage = frostboltMin[rank], family = FROSTBOLT, key = "frostbolt" }
    end

    local function usableBolt(id)
        local bolt = bolts[id]
        if bolt and not Facade.DamageImmunity(bolt.key, state.now) then
            return bolt
        end
    end

    local function eligibleBolt(id, casting)
        local bolt = usableBolt(id)
        return bolt and (casting or id == bolt.family[knownRank(bolt.family)])
    end

    spec:RegisterStateTable("mage_pending_bolt", { wait_for_impact = false, defer_finisher = false })
    spec:RegisterHook("reset_precast", function()
        local pending = state.mage_pending_bolt
        pending.wait_for_impact, pending.defer_finisher = false, false
        if not state.spec.arcane or not state.mage_leveling_damage then
            return
        end
        local hp = Facade.TargetHealthCurrent()
        if hp then
            if hp > 0 and hp <= maxBoltDamage then
                pending.wait_for_impact = Facade.TargetHasPendingProjectile(function(id)
                    local bolt = usableBolt(id)
                    return bolt and hp <= bolt.damage
                end)
            end
            return
        end
        local lifetime = state.target.real_ttd
        local short = lifetime <= finishWindow
        -- A low health band can justify waiting for a full-rank bolt on a short pull. The projectile
        -- bounds the wait even when there's no lifetime estimate yet and the mob survives.
        if (short or lifetime == 3600) and normalTargetHealthAtMost(0.10) then
            pending.wait_for_impact = Facade.TargetHasPendingProjectile(function(id)
                return eligibleBolt(id, false)
            end)
        end
        if not pending.wait_for_impact and (short or lowNormalTarget()) then
            -- A downrank can still need a follow-up. Defer speculative finishers until it launches.
            pending.defer_finisher = Facade.TargetHasPendingProjectile(eligibleBolt)
        end
    end)
end

-- Barrage halves the interval between missiles at every rank. Each tick still has to reach the target.
local function freeMissilesFit(window, ticks)
    local barrage = state.buff.missile_barrage.up
    if
        not (barrage or state.buff.clearcasting.up)
        or state.moving
        or state.locked_out_arcane
        or not state.action.arcane_missiles.known
        or state.action.arcane_missiles.disabled
        or Facade.DamageImmunity("arcane_missiles", state.now)
        or plain(Facade.C_Spell.IsSpellInRange(ARCANE_MISSILES[1], "target")) ~= true
    then
        return false
    end
    return ticks * (barrage and 0.5 or 1) * state.haste + projectileTravel() <= window
end
spec:RegisterStateExpr("mage_leveling_two_missiles", function()
    return freeMissilesFit(finishingLifetime(), 2)
end)
spec:RegisterStateExpr("mage_leveling_one_missile", function()
    return freeMissilesFit(finishingLifetime(), 1)
end)

spec:RegisterStateExpr("mage_leveling_wand_finish", function()
    if
        time <= 0
        or not groupEngaged()
        or moving
        or not state.ranged.wand
        or not action.shoot.known
        or action.shoot.disabled
        or plain(Facade.C_Spell.IsSpellUsable(5019)) ~= true
        or plain(Facade.C_Spell.IsSpellInRange(5019, "target")) ~= true
    then
        return false
    end
    -- The observed character-sheet damage already includes ranged modifiers. Never compare a health percentage
    -- to the wand's damage, or use the simulation's default wand speed as a measured shot.
    local speed, low, high = Facade.ObservedStat("UnitRangedDamage")
    if not speed or speed <= 0 or low <= 0 or high < low then
        return false
    end
    local untilShot = speed
    if state.mage_wand.shooting and (state.swings.ranged_actual or 0) > 0 and state.swings.ranged_speed > 0 then
        untilShot = state.index == 1 and state.swings.ranged_projected - state.now or state.swing.ranged.remains
    end
    local first, lifetime = untilShot + projectileTravel(), finishingLifetime()
    if first > lifetime then
        return false
    end
    local hp = Facade.TargetHealthCurrent()
    if hp then
        if hp <= low then
            return hp > 0
        end
        local second = first + speed
        return hp <= 2 * low and second <= min(finishWindow, lifetime) and not freeMissilesFit(second, 2)
    end
    return first <= finishWindow
        and (lifetime <= finishWindow or lowNormalTarget())
        and not freeMissilesFit(min(lifetime, finishWindow), 2)
end)

spec:RegisterStateExpr("mage_leveling_finisher", function()
    if time <= 0 or not groupEngaged() then
        return false
    end
    if finishingLifetime() <= finishWindow or state.mage_leveling_wand_finish then
        return true
    end
    local hp = Facade.TargetHealthCurrent()
    if hp then
        return hp > 0 and hp <= (FIRE_BLAST_MIN[knownRank(FIRE_BLAST)] or 0)
    end
    return lowNormalTarget()
end)

-- The press gate uses the floor. A hidden pool can guarantee Rank 1 even while the highest rank's cost
-- is between its bounds. Earlier damage entries still take priority whenever they are affordable.
spec:RegisterStateExpr("mage_leveling_downrank", function()
    local floor = state.mana.lo
    return floor >= action.frostbolt_rank_1.cost and floor < action.frostbolt.cost and groupEngaged()
end)

local manaPower = Enum.PowerType.Mana
spec:RegisterStateExpr("mage_leveling_fire_blast_mana", function()
    local cost = action.fire_blast.cost
    if state.index ~= 1 or cost <= 0 then
        return true
    end
    -- The first icon already looks past the GCD. A regen forecast can cross the cost before a mana tick arrives.
    local _, short = Facade.C_Spell.IsSpellUsable(FIRE_BLAST[1])
    local _, floor = Facade.UnitPower("player", manaPower)
    return plain(short) ~= true and floor >= cost
end)

local manaFillers = { "arcane_blast", "frostbolt", "fireball" }
spec:RegisterStateExpr("mage_leveling_oom", function()
    if not groupEngaged() then
        return false
    end
    local trained = false
    for _, key in ipairs(manaFillers) do
        local ability = action[key]
        if ability.known and not ability.disabled then
            trained = true
            if state.mana.hi >= ability.cost then
                return false
            end
        end
    end
    return trained
end)

spec:RegisterStateExpr("mage_leveling_fireball", function()
    -- Fireball's next trainer rank precedes Frostbolt's next one (6 vs 8, 12 vs 14, and so on).
    return knownRank(FIREBALL) > knownRank(FROSTBOLT)
end)

local function within(unit, yards)
    local _, upper = Facade.RangeLib(unit)
    return type(upper) == "number" and upper <= yards
end

local function canSheep()
    local kind = state.target.creature_type
    return not state.target.is_boss and (kind == "beast" or kind == "humanoid" or kind == "critter")
end

-- The cast ranks and the separate Forever aura ranks seen on other players' targets.
local POLYMORPH_AURA = 1320379
local sheepIDs = {
    [118] = true,
    [12824] = true,
    [12825] = true,
    [12826] = true,
    [POLYMORPH_AURA] = true,
    [1324187] = true,
    [1324188] = true,
    [1324189] = true,
}
local sheepReadAt, sheepOn = {}, {}
local function observedSheep(unit)
    local t = Facade.GetTime()
    if sheepReadAt[unit] ~= t then
        sheepReadAt[unit] = t
        sheepOn[unit] = Facade.UnitHasObservedDebuff(unit, sheepIDs) == true
    end
    return sheepOn[unit]
end
spec:RegisterEvent("PLAYER_TARGET_CHANGED", function()
    sheepReadAt.target = nil
end)

local function assignedSheep()
    local instance = mageInstance()
    return plain(Facade.GetRaidTargetIndex("target")) == 5
        and (instance == "none" or instance == "party" or instance == "scenario")
        and plain(Facade.UnitIsPlayer("target")) == false
        and canSheep()
end

-- The player selects a marked target deliberately. An observed sheep is protected even if its marker is removed.
spec:RegisterStateExpr("mage_leveling_hold_cc", function()
    return debuff.polymorph.up or observedSheep("target") or assignedSheep()
end)

spec:RegisterStateExpr("mage_leveling_polymorph", function()
    return assignedSheep()
        and attackableNPC(true)
        and debuff.polymorph.down
        and not observedSheep("target")
        and debuff.fireball.down
        and debuff.pyroblast.down
        and debuff.ignite.down
        and state.active_dot.polymorph == 0
        and (not moving or buff.presence_of_mind.up)
        and Facade.SpellRankInRange(118, "target") == true
        and not Facade.DebuffImmunity("polymorph", Facade.UnitGUID("target"), now)
end)

-- Both selected and additional mobs must be attacking the same group tank in ground-target range.
-- The player places the spell. Distances between enemies are unavailable.
do
    local plates, victims = {}, {}
    for i = 1, 40 do
        plates[i] = "nameplate" .. i
        victims[i] = plates[i] .. "target"
    end

    local damageDots = { [412538] = true } -- Ignite
    for _, ids in ipairs({ FIREBALL, PYROBLAST }) do
        for _, id in ipairs(ids) do
            damageDots[id] = true
        end
    end

    local function soloOutdoors()
        return mageInstance() == "none"
            and plain(Facade.GetNumGroupMembers()) == 0
            and plain(Facade.IsInGroup()) == false
    end

    local function attackingMage(unit, victim)
        return plain(Facade.UnitExists(unit)) == true
            and plain(Facade.UnitIsDeadOrGhost(unit)) == false
            and plain(Facade.UnitCanAttack("player", unit)) == true
            and plain(Facade.UnitIsPlayer(unit)) == false
            and plain(Facade.UnitAffectingCombat(unit)) == true
            and plain(Facade.UnitIsUnit(victim, "player")) == true
    end

    local function sheepableAdd(unit, guid)
        local _, creature = Facade.UnitCreatureType(unit)
        creature = plain(creature)
        local classification = plain(Facade.UnitClassification(unit))
        local unitLevel = plain(Facade.UnitLevel(unit))
        return (creature == 1 or creature == 7 or creature == 8) -- Beast, Humanoid or Critter
            and classification ~= nil
            and classification ~= "worldboss"
            and type(unitLevel) == "number"
            and unitLevel > 0
            and Facade.SpellRankInRange(118, unit) == true
            and not observedSheep(unit)
            -- When combat hides the live list, the selected-target check also consults our modeled DoTs.
            and not Facade.UnitHasObservedDebuff(unit, damageDots)
            and not Facade.DebuffBlocked("polymorph", state.now, guid)
    end

    local sheepScanAt, sheepOnPlate
    local function visibleSheep()
        local t = Facade.GetTime()
        if sheepScanAt ~= t then
            sheepScanAt, sheepOnPlate = t, false
            for i = 1, #plates do
                if plain(Facade.UnitExists(plates[i])) == true and observedSheep(plates[i]) then
                    sheepOnPlate = true
                    break
                end
            end
        end
        return sheepOnPlate
    end

    local function otherAttacker(current, needsPolymorph)
        for i = 1, #plates do
            local unit = plates[i]
            if attackingMage(unit, victims[i]) then
                local guid = Facade.UnitGUID(unit)
                if guid and guid ~= current and (not needsPolymorph or sheepableAdd(unit, guid)) then
                    return true
                end
            end
        end
        return false
    end

    local function selectedSheepAdd()
        local guid = Facade.UnitGUID("target")
        return guid ~= nil
            and not state.target.is_boss
            and not state.target.is_dummy
            and attackingMage("target", "targettarget")
            and sheepableAdd("target", guid)
            and state.debuff.polymorph.down
            and state.debuff.fireball.down
            and state.debuff.pyroblast.down
            and state.debuff.ignite.down
            and otherAttacker(guid, false)
    end

    spec:RegisterStateExpr("mage_solo_polymorph", function()
        local selected = state.cycleInfo.selected
        if
            state.display ~= "Primary"
            or state.index ~= 1
            or state.offset ~= 0 and not selected
            or state.combat == 0
            or not state.settings.cycle
            or not soloOutdoors()
            or state.mage_incapacitated
            or state.active_dot.polymorph ~= 0
            or moving and buff.presence_of_mind.down
            or state.mana.current < action.polymorph_rank_1.cost
            or visibleSheep()
        then
            return false
        end
        if selected then
            -- The player has switched. Keep the cast queued behind the current cast or GCD.
            return selectedSheepAdd()
        end
        local current = Facade.UnitGUID("target")
        if
            not current
            or target.is_dummy
            or target.is_boss
            or state.mage_leveling_hold_cc
            or not attackingMage("target", "targettarget")
        then
            return false
        end
        return otherAttacker(current, true)
    end)

    local directDamage = {
        arcane_blast = true,
        arcane_missiles = true,
        arcane_wrath = true,
        fire_blast = true,
        fireball = true,
        frost_blast = true,
        frostbolt = true,
        frostbolt_rank_1 = true,
        frostfire_bolt = true,
        ice_lance = true,
        pyroblast = true,
        scorch = true,
        shoot = true,
    }
    local areaDamage = {
        arcane_explosion = true,
        blast_wave = true,
        blizzard = true,
        cone_of_cold = true,
        flamestrike = true,
        frost_nova = true,
        frost_nova_rank_1 = true,
    }
    spec:RegisterHook("IsUsable", function(key)
        if (directDamage[key] or areaDamage[key]) and soloOutdoors() then
            if
                state.debuff.polymorph.up
                or observedSheep("target")
                or areaDamage[key] and ((Facade.DebuffCount(POLYMORPH_AURA, state.now) or 0) > 0 or visibleSheep())
            then
                return false, "would break Polymorph"
            end
        end
    end)

    local members = { "party1", "party2", "party3", "party4" }
    local function tankOnTarget()
        for _, member in ipairs(members) do
            if plain(Facade.UnitIsUnit("targettarget", member)) == true and Facade.GroupRole(member) == "TANK" then
                return member
            end
        end
    end
    local function couldBreakSheep(unit, radius)
        if plain(Facade.GetRaidTargetIndex(unit)) ~= 5 and not observedSheep(unit) then
            return false
        end
        local near = Facade.RangeLib(unit)
        return type(near) ~= "number" or near <= radius
    end
    local function clearNova()
        for i = 1, #plates do
            local unit = plates[i]
            if
                plain(Facade.UnitExists(unit)) == true
                and plain(Facade.UnitCanAttack("player", unit)) == true
                and plain(Facade.UnitIsDeadOrGhost(unit)) == false
                and couldBreakSheep(unit, 10)
            then
                return false
            end
        end
        return true
    end
    local checkedAt, pack = -1, false
    local function checkPack(t)
        if checkedAt == t then
            return pack
        end
        checkedAt, pack = t, false
        local tank = tankOnTarget()
        if not tank or not within("target", 30) then
            return false
        end
        for i = 1, #plates do
            local unit = plates[i]
            if
                plain(Facade.UnitExists(unit)) == true
                and plain(Facade.UnitIsDeadOrGhost(unit)) == false
                and plain(Facade.UnitCanAttack("player", unit)) == true
            then
                if
                    couldBreakSheep(unit, 40)
                    or plain(Facade.UnitIsUnit(victims[i], "player")) == true and within(unit, 30)
                then
                    pack = false
                    return false
                end
                if
                    not pack
                    and plain(Facade.UnitIsPlayer(unit)) == false
                    and plain(Facade.UnitAffectingCombat(unit)) == true
                    and plain(Facade.UnitIsUnit(unit, "target")) == false
                    and plain(Facade.UnitIsUnit(victims[i], tank)) == true
                    and within(unit, 30)
                then
                    pack = true
                end
            end
        end
        return pack
    end
    spec:RegisterStateExpr("mage_leveling_pack", function()
        return state.combat > 0
            and mageInstance() == "party"
            and not solo
            and state.toggle.mode ~= "single"
            and state.max_targets ~= 1
            and state.mage_leveling_damage
            and state.active_dot.polymorph == 0
            and checkPack(now)
    end)
    spec:RegisterStateExpr("mage_leveling_nova", function()
        return state.combat > 0
            and state.mage_leveling_damage
            and not target.is_boss
            and target.is_targeting_player
            and debuff.casting.down
            and debuff.frost_nova.down
            and debuff.frostbite.down
            and state.active_dot.polymorph == 0
            -- Item and interact probes estimate range. Leave a margin inside Nova's 10-yard radius.
            and within("target", 8)
            and clearNova()
            and not Facade.DebuffImmunity("frost_nova", Facade.UnitGUID("target"), now)
    end)
end

spec:RegisterStateExpr("mage_leveling_recover", function()
    local instance = mageInstance()
    return (instance == "none" or instance == "party" or instance == "scenario")
        and state.combat == 0
        and plain(Facade.UnitAffectingCombat("player")) == false
        and plain(Facade.UnitIsDeadOrGhost("player")) == false
        and plain(Facade.IsMounted()) == false
        and Facade.PlayerEatingOrDrinking() ~= true
        and not moving
        and not state.mage_incapacitated
        and not buff.casting.up
        and (plain(Facade.UnitExists("target")) == false or plain(Facade.UnitIsDead("target")) == true)
end)

spec:RegisterStateExpr("mage_leveling_corpse", function()
    if
        not state.mage_leveling_recover
        or plain(Facade.UnitExists("target")) ~= true
        or plain(Facade.UnitIsDead("target")) ~= true
        or plain(Facade.UnitCanAttack("player", "target")) ~= true
        or not (target.creature_type == "humanoid" or target.is_undead)
        or plain(Facade.C_Spell.IsSpellUsable(20577)) ~= true
    then
        return false
    end
    local inRange = plain(Facade.C_Spell.IsSpellInRange(20577, "target"))
    return inRange == true or inRange == nil and within("target", 5)
end)

-- The value of the highest known rank (the first rank's before any is known).
local function byRank(values, ids)
    return function()
        return values[knownRank(ids)] or values[1]
    end
end

-- The same, less Frost Channeling's -5% a rank (DB2 11160 effect 0, aura 108 misc 14 -15% at the top rank; its mask
-- names Frostbolt, Frostfire Bolt, Cone of Cold, Ice Lance, Ice Barrier, Blizzard, Frost Nova and Ice Block (bit 19);
-- wowsims's FFB log: 314.5 = 370 x 0.85 at 3/3, its Frost log: Cone of Cold 527.25, Ice Barrier 456).
local function frostChanneled(values, ids)
    return function()
        return (values[knownRank(ids)] or values[1]) * (1 - 0.05 * talent.frost_channeling.rank)
    end
end

-- Master of Elements (29074, 3 ranks; wowsims talents_fire.go registerMasterOfElements): a Fire or Frost cast's crit
-- refunds 10% a rank of its base cost (the rank's cost before Frost Channeling). Crits are seen only through the cast's
-- own (`onCrit`, Families/Now.lua), so the belief is a lower bound where none is seen: no expected value is added
-- (a read of the crit chance would be, if it proves plain in combat: needs in-game check). A closure per ability.
local function rankOfCast(ids, spellID)
    for i = 1, #ids do
        if ids[i] == spellID then
            return i
        end
    end
    return knownRank(ids)
end

local function mastered(costs, ids)
    return function()
        local r = talent.master_of_elements.rank
        if r > 0 then
            -- luacheck: push read globals cast_id
            gain(0.1 * r * (costs[rankOfCast(ids, cast_id)] or costs[1]), "mana")
            -- luacheck: pop
        end
    end
end

-- Each spell refuses while an interrupt has its school locked out (Hekili_Shared's locked_out_<school>, C10). A new
-- closure per ability: each field function runs in the environment the engine gives it (in the belief's `now` context
-- the names are absent: never locked).
local function unlocked(school)
    if school == "arcane" then
        return function()
            return not locked_out_arcane, "arcane locked out"
        end
    elseif school == "fire" then
        return function()
            return not locked_out_fire, "fire locked out"
        end
    elseif school == "frost" then
        return function()
            return not locked_out_frost, "frost locked out"
        end
    end
    return function() -- frostfire: either school's lockout
        return not (locked_out_fire or locked_out_frost), "fire or frost locked out"
    end
end

-- A hard cast's `now` or `handler`: spends Presence of Mind (DB2 12043 aura 108 misc 10 -100% cast time on every cast
-- below, by the class mask; wowsims presence_of_mind.go: the first cast of its scope with a cast time takes it). Each
-- cast time reads it: 0 while it is up.
-- With `spends` (a `handler`'s): a Fingers of Frost charge spent too (below; Fire Blast's `now` spends it too, the other
-- casts leave the belief's charges to the aura walk).
local function casts(spends)
    return function()
        removeBuff("presence_of_mind")
        if spends and buff.fingers_of_frost.up then
            removeStack("fingers_of_frost")
        end
    end
end

-- Winter's Chill (11180, 5 ranks; wowsims talents_frost.go registerWinterChill): a landed Frostbolt adds a stack of the
-- target's Winter's Chill (12579: 5 at most, 15 s; Cone of Cold spends them). Frostbolt's belief reads the stack
-- at impact, so Cone of Cold can consume the previous stack while the missile is still traveling.
-- shortcut: the roll (20% a rank) is unseen, so ranks 1-4 add a stack on every Frostbolt as rank 5 (100%) does;
-- upgrade if a pack reads the stack below 5/5.
local function chilled(spends, boltRanks)
    return function()
        removeBuff("presence_of_mind")
        if spends and buff.fingers_of_frost.up then
            removeStack("fingers_of_frost")
        end
        if boltRanks then
            -- luacheck: push read globals cast_id
            local rank = spends and knownRank(boltRanks) or rankOfCast(boltRanks, cast_id)
            -- luacheck: pop
            applyDebuff("target", "frostbolt_slow", (FROSTBOLT_CHILL[rank] or 5) * (1 + 0.11 * talent.permafrost.rank))
        end
        if talent.winters_chill_talent.rank > 0 then
            if boltRanks and not spends then
                addDebuffStack("winters_chill")
            else
                applyDebuff("target", "winters_chill", nil, min(5, debuff.winters_chill.stack + 1))
            end
        end
    end
end

-- Arcane Meditation (18462): 17/33/50% of the spirit regen while casting by rank (wowsims's curve, e5a9cd2a2d).
local ARCANE_MEDITATION = { 0.17, 0.33, 0.5 }
-- Mage Armor's spirit regen while casting: 50% on every rank (the pin's and the DB2's aura 134 on 6117, 22782, 22783;
-- the Arcane log's casting rate equals its outside one at Arcane Meditation 3/3). Ice and Frost Armor: none.
local MAGE_ARMOR_SHARE = 0.5

-- The five-second rule (C3): spirit and mp5 regen per second, the declared starting point the out-of-combat read and
-- the in-combat calibration replace, as wowsims's logs measure them at 60 (the P1 gear, 29.13 a second outside the
-- rule in every build): Arcane all of it while casting (Arcane Meditation 3/3's 50% + Mage Armor 50%: share 1), so
-- spirit 0 and mp5 29.13; Fire and Frostfire half (Mage Armor's 50%: share 0.5), 14.57 / 14.56 (the logs' Tag 2 /
-- Tag 1); the seeds the spec's build (gear and its talents; the out-of-combat read replaces them).
-- Forever's Spirit regen is `6.25 + Spirit/8` a second for every class (wowsims mana.go:75-76). UNMEASURED in game.
-- The static share (L961/L963): the armor believed up (Mage Armor's 50%) + Arcane Meditation's rank. The out-of-combat
-- regen pair is the game's own (casting M + cS, the rest (1 - c)S), so the share only unmixes S for Evocation's x 16
-- and moves the parts when our own armor cast changes it mid-fight (Resources.lua I.ShareRead); no regen entry, so the
-- calibration is undisturbed. It is the regen instance of the stored-parts rule (L971): the armor's part is c's 0.5 of
-- S, removed or added exactly at our swap. Read at the build, at each combat start and after each of our casts.
-- shortcut: an armor lost mid-fight without our cast (a dispel) keeps its share until our next cast or pull.
-- Evocation (12051, 8 s): spirit regen +1500% (aura 110) and all of it while casting (aura 134): the learned spirit
-- regen x 16 in and out of the rule (wowsims evocation.go:11-27; its logs 466 a second).
-- state.spec: the functions run in the state's environment (the file's `spec` is the class).
spec:RegisterResource(
    Enum.PowerType.Mana,
    {
        evocation = { aura = "evocation", spirit = 16, share = 1 },
    },
    nil,
    {
        fsr = {
            spirit = function()
                return state.spec.arcane and 0 or 14.57
            end,
            mp5 = function()
                return state.spec.arcane and 29.13 or 14.56
            end,
            share = function()
                return (buff.mage_armor.up and MAGE_ARMOR_SHARE or 0)
                    + (ARCANE_MEDITATION[talent.arcane_meditation.rank] or 0)
            end,
        },
        base = 1213, -- a fraction cost is of base mana (wowsims's ExtraClassBaseStats, level 60; Spec.lua)
        rest = "max", -- mana rests full out of combat
    }
)

-- The cost modifiers, each on the class mask's registered rank-1 IDs (DB2 SpellEffect masks against SpellClassSet 3;
-- Arcane Wrath's mask is wowsims's): Clearcasting (12536: -100%, a charge), Missile Barrage (400589: Arcane Missiles
-- -100%, a charge), Arcane Power (12042: +30%; Arcane Wrath inside its mask: wowsims's data, word 1 0x9000 covering its
-- 0x8000, and its log's 513.5 = 395 x 1.3 while Arcane Power is up).
-- Arcane Missiles (5143) keeps Clearcasting when Missile Barrage pays for the cast (wowsims ef6fb99ee1): its own
-- registration with `unless`; every other spell in the mask still spends it while Barrage is up.
spec:RegisterCostMod({
    aura = "clearcasting",
    pct = -1,
    charges = 1,
    -- Cone of Cold, Ice Lance, Blizzard and Frost Nova too (the mask's bits 9, 17, 7, 6; Ice Barrier and Ice Block not):
    -- wowsims's Frost log casts Cone of Cold for 0 under it (72.00)
    spells = { 400574, 2136, 133, 116, 401502, 11366, 2948, 1326079, 120, 1312002, 10, 122, 1449, 2120, 11113, 1326053 },
})
spec:RegisterCostMod({ aura = "clearcasting", pct = -1, charges = 1, spells = { 5143 }, unless = "missile_barrage" })
spec:RegisterCostMod({ aura = "missile_barrage", pct = -1, charges = 1, spells = { 5143 } })
-- Arcane Charges (400573): +100% of Arcane Blast's cost a stack, on the whole price (wowsims arcane_charge.go parses it
-- per stack, then multiplies it with the others; L1793 item 1).
spec:RegisterCostMod({ aura = "arcane_blast", pct = 1.0, perStack = true, spells = { 400574 } })
spec:RegisterCostMod({
    aura = "arcane_power",
    pct = 0.3,
    spells = { 400574, 5143, 2136, 133, 116, 401502, 11366, 2948, 1326079, 1449, 2120, 11113, 1326053 },
})

spec:RegisterAuras({
    -- Arcane Blast's charges: +100% to its own cost a stack, 4 at most, 18 s from the first (hotfix 113554, wowsims
    -- 5508974417; the DB2 70707 base file: +175%, 15 s). Nothing else spends them (wowsims arcane_charge.go).
    arcane_blast = { id = 400573, duration = 18, max_stack = 4 },
    -- The procs (unseen; the player aura walk reads them where plain): the next Arcane Missiles free in half the time;
    -- Pyroblast's cast -25% a stack; the next 2 spells as if the target were Frozen; the next spell free.
    missile_barrage = { id = 400589, duration = 15, max_stack = 1, reapplies = true },
    heating_up = { id = 400625, duration = 20, max_stack = 3, reapplies = true },
    -- 400670: the id the client's Cooldown Manager links for the talent's item (audit A1; the pin registers 400669 only)
    fingers_of_frost = { id = 400669, copy = { 400670 }, duration = 15, max_stack = 2, reapplies = true },
    clearcasting = { id = 12536, duration = 15, max_stack = 1, reapplies = true },
    arcane_power = { id = 12042, duration = 15, max_stack = 1 },
    presence_of_mind = { id = 12043, duration = 3600, max_stack = 1 }, -- until the next cast (DB2 -1)
    -- until 3 crits (DB2 -1; unseen): the Cooldown Manager's item links 28682 (the crit counter, 10 stacks, applied and
    -- removed with 11129: wowsims combustion.go), so its loss ends the belief's aura where the 3 crits are unseen
    combustion = { id = 11129, copy = { 28682 }, duration = 3600, max_stack = 1 },
    evocation = { id = 12051, duration = 8, tick_time = 1, max_stack = 1 },
    -- The armors (audit B2; the pin's rank lists, one up at a time): only Mage Armor's 50% regen while casting matters
    -- to the mana model; a rank's aura carries its spell's id.
    mage_armor = { id = 6117, copy = { 22782, 22783 }, duration = 1800, max_stack = 1 },
    ice_armor = { id = 7302, copy = { 7320, 10219, 10220 }, duration = 1800, max_stack = 1 },
    frost_armor = { id = 168, copy = { 7300, 7301 }, duration = 1800, max_stack = 1 },
    -- The target's (unreadable in combat), modelled from our Scorches: Improved Scorch's 3% more Fire damage from us a
    -- stack, 5 at most, 30 s (wowsims: each Mage's own).
    fire_vulnerability = { id = 22959, duration = 30, max_stack = 5 },
    -- The DoTs our Fireball and Pyroblast leave on the target (wowsims pin spelldata: Fireball 2 s ticks over 4 s at
    -- rank 1, 6 s at ranks 2-3, 8 s after; Pyroblast 3 s over 12 s): the belief composes their tick schedules, so a
    -- tick's crit is never read as a cast's own (ledger L1415 as reworded L1418).
    fireball = {
        id = 133,
        copy = rest(FIREBALL),
        duration = function()
            local r = knownRank(FIREBALL)
            return r > 3 and 8 or r > 1 and 6 or 4
        end,
        tick_time = 2,
        dot = "debuff",
        max_stack = 1,
    },
    pyroblast = { id = 11366, copy = rest(PYROBLAST), duration = 12, tick_time = 3, dot = "debuff", max_stack = 1 },
})

-- Fingers of Frost (wowsims talents_frost.go registerFingersOfFrost): every damage spell cast, a channel aside, spends a
-- charge (the cast that granted them none: the grant, a Chill's 15% roll on its hit, is unseen, so the sim spends on
-- every cast). Each `handler` below with `spends` set.
-- shortcut: Arcane Missiles spends one a landed missile; its channel spends none here, and no build that casts it takes
-- Fingers of Frost; upgrade if a pack does.

-- An instant's `handler` (Fire Blast): only the charge.
local function fingered()
    return function()
        if buff.fingers_of_frost.up then
            removeStack("fingers_of_frost")
        end
    end
end

-- A Scorch's `now` or `handler`: Fire Vulnerability's stack (wowsims scorch.go: on a landed Scorch, at Improved
-- Scorch's chance), and Presence of Mind spent.
-- shortcut: the roll is unseen, so ranks 1-2 (33% / 67%) add a stack on every Scorch as rank 3 (100%) does; upgrade
-- if a pack reads the stack below 3/3.
local function scorched(spends)
    return function()
        removeBuff("presence_of_mind")
        if spends and buff.fingers_of_frost.up then
            removeStack("fingers_of_frost")
        end
        if talent.improved_scorch.rank > 0 then
            applyDebuff("target", "fire_vulnerability", nil, min(5, debuff.fire_vulnerability.stack + 1))
        end
    end
end

-- A Pyroblast's: every Heating Up stack spent unless Presence of Mind made it instant (wowsims talents_fire.go).
local function pyroblasted(spends)
    return function()
        if spends and buff.fingers_of_frost.up then
            removeStack("fingers_of_frost")
        end
        if not buff.presence_of_mind.up then
            removeBuff("heating_up")
        end
        removeBuff("presence_of_mind")
    end
end

-- An Arcane Blast's: a charge (the run keeps the first charge's end: wowsims arcane_charge.go), and Presence of Mind
-- spent.
local function charged(spends)
    return function()
        removeBuff("presence_of_mind")
        if spends and buff.fingers_of_frost.up then
            removeStack("fingers_of_frost")
        end
        addStack("arcane_blast", buff.arcane_blast.up and buff.arcane_blast.remains or nil)
    end
end

-- Presence of Mind and Combustion share category 1151's 180 s (DB2 SpellCategories): each sets the other's.
-- shortcut: both are "disabled while active" (their cooldown starts when the effect ends); here it starts at the cast,
-- the client's cooldown read corrects it.
local function shares(other, aura)
    return function()
        setCooldown(other, 180)
        applyBuff(aura)
    end
end

local function frostbolt(rankOne)
    local ids = rankOne and { FROSTBOLT[1] } or FROSTBOLT
    return {
        id = 116,
        expects = "travel",
        velocity = 28,
        school = "frost",
        damageImmunity = "target",
        variantOf = rankOne and "frostbolt" or nil,
        exactRank = rankOne,
        suffix = rankOne and "(R1)" or nil,
        caption = rankOne and "R1" or nil,
        copy = not rankOne and rest(ids) or nil,
        startsAtLanding = true,
        cast = function()
            local base = FROSTBOLT_CAST[knownRank(ids)] or FROSTBOLT_CAST[1]
            return buff.presence_of_mind.up and 0 or (base - 0.1 * talent.improved_frostbolt.rank) * haste
        end,
        cooldown = 0,
        gcd = "spell",

        spend = frostChanneled(FROSTBOLT_COST, ids),
        spendType = "mana",

        startsCombat = true,
        known = knows(ids),
        usable = unlocked("frost"),

        now = not rankOne and chilled(false, ids) or nil,
        handler = chilled(true, ids),
        onCrit = mastered(FROSTBOLT_COST, ids),
    }
end

spec:RegisterAbilities({
    -- 15% of base mana, +100% a charge (0.15, 0.3, 0.45, 0.6, 0.75 of base at 0-4 charges; hotfix 113554):
    -- `spendBase` prices each a fraction of base (Spec.lua).
    arcane_blast = {
        id = 400574,
        damageImmunity = "target",
        damageImmunitySchool = "arcane",
        copy = rest(ARCANE_BLAST),
        cast = function()
            return buff.presence_of_mind.up and 0 or 1.5 * haste -- ruling M9 (the DB2: 2.5)
        end,
        cooldown = 0,
        gcd = "spell",

        spend = function()
            return 0.15 -- each Arcane Charge's +100% is the cost modifier below, on the rounded whole
        end,
        spendType = "mana",
        spendBase = true,

        startsCombat = true,
        known = knows(ARCANE_BLAST),
        usable = unlocked("arcane"),

        now = charged(),
        handler = charged(true),
    },

    -- A channel: a missile a second (3, 4, then 5 s); under Missile Barrage 2.5 s with a missile every 0.5 s, free (its
    -- cost modifier takes the charge).
    arcane_missiles = {
        id = 5143,
        damageImmunity = "target",
        damageImmunitySchool = "arcane",
        copy = rest(ARCANE_MISSILES),
        cast = function()
            local t = ARCANE_MISSILES_TIME[knownRank(ARCANE_MISSILES)] or 3
            return (buff.missile_barrage.up and t / 2 or t) * haste
        end,
        channeled = true,
        tick_time = function()
            return (buff.missile_barrage.up and 0.5 or 1) * haste
        end,
        cooldown = 0,
        gcd = "spell",

        spend = byRank(ARCANE_MISSILES_COST, ARCANE_MISSILES),
        spendType = "mana",

        startsCombat = true,
        known = knows(ARCANE_MISSILES),
        usable = unlocked("arcane"),
    },

    arcane_wrath = {
        id = 1326079,
        expects = "travel",
        velocity = 24, -- DB2 and wowsims Speed 24
        damageImmunity = "target",
        damageImmunitySchool = "arcane",
        copy = rest(ARCANE_WRATH),
        cast = function()
            -- Accelerant (Improved Fireball's 11069 node; wowsims): 0.1 s off a rank
            return buff.presence_of_mind.up and 0 or (3.5 - 0.1 * talent.improved_fireball.rank) * haste
        end,
        cooldown = 6,
        gcd = "spell",

        spend = byRank(ARCANE_WRATH_COST, ARCANE_WRATH),
        spendType = "mana",

        startsCombat = true,
        known = knows(ARCANE_WRATH),
        usable = unlocked("arcane"),

        now = casts(),
        handler = casts(true),
    },

    frostbolt = frostbolt(false),
    frostbolt_rank_1 = frostbolt(true),

    fireball = {
        id = 133,
        highestRank = true,
        expects = "travel",
        velocity = 24,
        school = "fire",
        damageImmunity = "target",
        copy = rest(FIREBALL),
        cast = function()
            local base = FIREBALL_CAST[knownRank(FIREBALL)] or FIREBALL_CAST[1]
            return buff.presence_of_mind.up and 0 or (base - 0.1 * talent.improved_fireball.rank) * haste
        end,
        cooldown = 0,
        gcd = "spell",

        spend = byRank(FIREBALL_COST, FIREBALL),
        spendType = "mana",

        startsCombat = true,
        known = knows(FIREBALL),
        usable = unlocked("fire"),

        now = casts(),
        handler = casts(true),
        onCrit = mastered(FIREBALL_COST, FIREBALL),
    },

    scorch = {
        id = 2948,
        damageImmunity = "target",
        damageImmunitySchool = "fire",
        copy = rest(SCORCH),
        cast = function()
            return buff.presence_of_mind.up and 0 or 1.5 * haste
        end,
        cooldown = 0,
        gcd = "spell",

        spend = byRank(SCORCH_COST, SCORCH),
        spendType = "mana",

        startsCombat = true,
        known = knows(SCORCH),
        usable = unlocked("fire"),

        now = scorched(),
        handler = scorched(true),
        onCrit = mastered(SCORCH_COST, SCORCH),
    },

    -- 6 s, -25% a Heating Up stack (DB2 400625 aura 108 misc 10): 1.5 s at three.
    pyroblast = {
        id = 11366,
        expects = "travel",
        velocity = 24,
        school = "fire",
        damageImmunity = "target",
        copy = rest(PYROBLAST),
        cast = function()
            return buff.presence_of_mind.up and 0 or 6 * (1 - 0.25 * buff.heating_up.stack) * haste
        end,
        cooldown = 0,
        gcd = "spell",

        spend = byRank(PYROBLAST_COST, PYROBLAST),
        spendType = "mana",

        startsCombat = true,
        known = knows(PYROBLAST),
        usable = unlocked("fire"),

        now = pyroblasted(),
        handler = pyroblasted(true),
        onCrit = mastered(PYROBLAST_COST, PYROBLAST),
    },

    fire_blast = {
        id = 2136,
        damageImmunity = "target",
        damageImmunitySchool = "fire",
        copy = rest(FIRE_BLAST),
        cast = 0,
        cooldown = function()
            local r = talent.wake_of_fire.rank
            return 8 - (r > 0 and (WAKE_OF_FIRE[r] or WAKE_OF_FIRE[#WAKE_OF_FIRE]) or 0)
        end,
        gcd = "spell",

        spend = byRank(FIRE_BLAST_COST, FIRE_BLAST),
        spendType = "mana",

        startsCombat = true,
        known = knows(FIRE_BLAST),
        usable = unlocked("fire"),

        now = fingered(),
        handler = fingered(),
        onCrit = mastered(FIRE_BLAST_COST, FIRE_BLAST),
    },

    -- Frostfire: locked out by either school's lockout. Improved Fireball's -0.1 s a rank reaches it (DB2 11069's mask
    -- word 1 0x1000, Frostfire Bolt's; wowsims's FFB log: 2.5 s unhasted at 5/5).
    frostfire_bolt = {
        id = 401502,
        expects = "travel",
        velocity = 24, -- no school: DB2 mask 20 (fire and frost), U7 deferred
        copy = rest(FROSTFIRE_BOLT),
        cast = function()
            return buff.presence_of_mind.up and 0 or (3 - 0.1 * talent.improved_fireball.rank) * haste
        end,
        cooldown = 0,
        gcd = "spell",

        spend = frostChanneled(FROSTFIRE_BOLT_COST, FROSTFIRE_BOLT),
        spendType = "mana",

        startsCombat = true,
        known = knows(FROSTFIRE_BOLT),
        usable = unlocked("frostfire"),

        now = casts(),
        handler = casts(true),
        onCrit = mastered(FROSTFIRE_BOLT_COST, FROSTFIRE_BOLT),
    },

    -- A channel of 8 s; its mana is the mana resource's evocation regen entry (spirit x 16, all of it while casting)
    -- while its aura is up (a channel's `handler` never runs in Hekili's simulation: `start`).
    evocation = {
        id = 12051,
        cast = 8,
        channeled = true,
        tick_time = 1,
        cooldown = 480,
        gcd = "spell",

        startsCombat = false,
        known = knows({ 12051 }),
        usable = unlocked("arcane"),

        now = function()
            applyBuff("evocation")
        end,
        start = function()
            applyBuff("evocation")
        end,
    },

    -- Off the GCD (DB2 start recovery 0); 30 s category cooldown; locks the target's school out for 10 s.
    counterspell = {
        id = 2139,
        cast = 0,
        cooldown = 30,
        gcd = "off",

        spend = 100,
        spendType = "mana",

        startsCombat = true,
        known = knows({ 2139 }),
        toggle = "interrupts",
        debuff = "casting",
        readyTime = state.timeToInterrupt,

        usable = unlocked("arcane"),

        handler = function()
            interrupt()
        end,
    },

    arcane_power = {
        id = 12042,
        cast = 0,
        cooldown = 180,
        gcd = "off",

        startsCombat = false,
        toggle = "cooldowns",
        known = knows({ 12042 }),

        now = function()
            applyBuff("arcane_power")
        end,
        handler = function()
            applyBuff("arcane_power")
        end,
    },

    presence_of_mind = {
        id = 12043,
        cast = 0,
        cooldown = 180,
        cooldownAfter = "presence_of_mind", -- cooldown on event (attribute 0x02000000): it starts when the aura ends
        gcd = "off",

        startsCombat = false,
        toggle = "cooldowns",
        known = knows({ 12043 }),

        usable = function()
            return not buff.presence_of_mind.up, "already up"
        end,

        now = shares("combustion", "presence_of_mind"),
        handler = shares("combustion", "presence_of_mind"),
    },

    combustion = {
        id = 11129,
        cast = 0,
        cooldown = 180,
        -- shortcut: no cast spends the aura here (its charges go on Fire crits, unmodelled), so the believed aura and
        -- the hold last until a read or the client's release takes it down; model the crit spend if a pack needs a recast
        cooldownAfter = "combustion", -- cooldown on event (attribute 0x02000000): it starts when the aura ends
        gcd = "off",

        startsCombat = false,
        toggle = "cooldowns",
        known = knows({ 11129 }),

        usable = function()
            return not buff.combustion.up, "already up"
        end,

        now = shares("presence_of_mind", "combustion"),
        handler = shares("presence_of_mind", "combustion"),
    },
})

-- Frost (wowsims/forever's frost.apl.json, the Frost (wowsims.com) pack): Cone of Cold on five Winter's Chill stacks,
-- Cold Snap to reset it, Ice Barrier kept for Frigid Power, Ice Lance on a Fingers of Frost charge, and the AoE list's
-- Blizzard. Values from the DB2 (costs, cooldowns, durations, the class masks: Frost Channeling's bit 19 names Cone of
-- Cold, Ice Lance, Ice Barrier and Blizzard) where wowsims's log agrees (Cone of Cold 527.25 = 555 x 0.95 and Ice
-- Barrier 456 = 480 x 0.95 under Frost Channeling 1/3). Blink (the list's pre-pull leap) is not in the pack: its line's
-- time reads Blink's aura duration, which the translator does not fold (the pack's `# Omitted:` line).
spec:RegisterAuras({
    -- The target's (unreadable in combat), modelled from our Frostbolts: Winter's Chill, 5 at most, 15 s.
    frostbolt_slow = { id = 116, copy = rest(FROSTBOLT), duration = 5, max_stack = 1 },
    frost_nova = { id = 122, copy = rest(FROST_NOVA), duration = 8, max_stack = 1 },
    winters_chill = { id = 12579, duration = 15, max_stack = 5 },
    -- Ice Barrier's shield (60 s or until it breaks: no damage taken is modelled) and its Frigid Power (1326891, the
    -- full 60 s however soon the shield breaks: wowsims ice_barrier.go), which the pack's Ice Barrier line reads.
    ice_barrier = { id = 11426, copy = { 13031, 13032, 13033 }, duration = 60, max_stack = 1 },
    frigid_power = { id = 1326891, duration = 60, max_stack = 1 },
    ice_block = { id = 11958, duration = 10, max_stack = 1 },
})

-- Ice Lance's or Cone of Cold's `now` or `handler`: a Fingers of Frost charge spent (a damage cast). Ice Lance on a
-- Frozen target (a charge up) adds a Winter's Chill stack first (wowsims rolls it at the cast's result, the charge still
-- up; the same shortcut as `chilled`), and sets Fire Blast's cooldown (category 19, 8 s: wowsims ice_lance.go).
-- shortcut: Fire Blast's cast does not set Ice Lance's (no pack casts both); upgrade if one does.
local function lanced()
    return function()
        if buff.fingers_of_frost.up then
            if talent.winters_chill_talent.rank > 0 then
                applyDebuff("target", "winters_chill", nil, min(5, debuff.winters_chill.stack + 1))
            end
            removeStack("fingers_of_frost")
        end
        setCooldown("fire_blast", 8)
    end
end
-- Cone of Cold spends every Winter's Chill stack on the target it lands on (wowsims consumeWintersChill).
local function coned()
    return function()
        if buff.fingers_of_frost.up then
            removeStack("fingers_of_frost")
        end
        removeDebuff("target", "winters_chill")
    end
end
local function frostNova(rankOne)
    local ids = rankOne and { FROST_NOVA[1] } or FROST_NOVA
    local other = rankOne and "frost_nova" or "frost_nova_rank_1"
    return {
        id = 122,
        school = "frost",
        variantOf = rankOne and "frost_nova" or nil,
        areaDebuff = not rankOne and { aura = "frost_nova", radius = 10 } or nil,
        exactRank = rankOne,
        suffix = rankOne and "(R1)" or nil,
        caption = rankOne and "R1" or nil,
        copy = not rankOne and rest(ids) or nil,
        cast = 0,
        cooldown = function()
            return 25 - 2 * talent.improved_frost_nova.rank
        end,
        gcd = "spell",

        spend = frostChanneled(FROST_NOVA_COST, ids),
        spendType = "mana",

        startsCombat = true,
        known = knows(ids),
        usable = unlocked("frost"),
        now = not rankOne and function()
            applyDebuff("target", "frost_nova")
        end or nil,
        handler = function()
            applyDebuff("target", "frost_nova")
            setCooldown(other, 25 - 2 * talent.improved_frost_nova.rank)
        end,
        onCrit = mastered(FROST_NOVA_COST, ids),
    }
end

-- Cold Snap: every Frost-only cooldown ends (wowsims cold_snap.go: Frost Nova, Cone of Cold, Ice Block and Ice Barrier).
-- `other` (the simulation's handler only): Ice Barrier's other key (L1808; the belief has one record, by ID).
local function snapped(other)
    return function()
        setCooldown("frost_nova", 0)
        setCooldown("cone_of_cold", 0)
        setCooldown("ice_block", 0)
        setCooldown("ice_barrier", 0)
        if other then
            setCooldown("frost_nova_rank_1", 0)
            setCooldown(other, 0)
        end
    end
end
-- `other` (the simulation's handler only): the key sharing the cooldown, Ice Barrier's other use (L1808).
local function barriered(other)
    return function()
        applyBuff("ice_barrier")
        applyBuff("frigid_power")
        if other then
            setCooldown(other, 30)
        end
    end
end
local function blocked()
    return function()
        applyBuff("ice_block")
    end
end

-- Shoot starts wand auto-repeat. The swing timer supplies shot timing independently of spellcasting.
do
    local autoRepeating = false
    local function stop()
        autoRepeating = false
    end
    spec:RegisterStateTable("mage_wand", { shooting = false })
    spec:RegisterEvent("START_AUTOREPEAT_SPELL", function()
        autoRepeating = true
    end)
    spec:RegisterEvent("STOP_AUTOREPEAT_SPELL", stop)
    spec:RegisterEvent("PLAYER_ENTERING_WORLD", function()
        autoRepeating = Facade.SpellAutoRepeatActive(5019) == true
    end)
    local function shotInProgress()
        return select(9, Facade.UnitCastingInfo("player")) == 5019
            or select(8, Facade.UnitChannelInfo("player")) == 5019
    end
    spec:RegisterHook("reset_preauras", function()
        state.mage_wand.shooting = state.ranged.wand
            and (autoRepeating or plain(Facade.C_Spell.IsCurrentSpell(5019)) or shotInProgress())
    end)
    spec:RegisterHook("runHandler", function(key)
        if state.mage_wand.shooting and action[key].gcd > 0 then
            state.mage_wand.shooting = false
        end
    end)
    spec:RegisterStateExpr("mage_leveling_wanding", function()
        return state.ranged.wand
            and state.mage_wand.shooting == true
            and not moving
            and plain(Facade.C_Spell.IsSpellInRange(5019, "target")) == true
    end)
    spec:RegisterAbilities({
        shoot = {
            id = 5019,
            texture = 132317, -- Ability_ShootWand
            expects = "travel",
            velocity = 20,
            school = "physical",
            cast = 0,
            autoRepeat = true,
            cooldown = 0,
            gcd = "off",
            startsCombat = true,
            known = knows({ 5019 }),
            usable = function()
                return state.ranged.wand
                    and not moving
                    and not buff.casting.up
                    and state.mage_wand.shooting == false
                    and plain(Facade.C_Spell.IsSpellUsable(5019)) == true
                    and plain(Facade.C_Spell.IsSpellInRange(5019, "target")) == true,
                    "requires a stationary Mage with an idle, usable wand in range"
            end,
            handler = function()
                state.mage_wand.shooting = true
            end,
        },
    })
end

spec:RegisterAbilities({
    cone_of_cold = {
        id = 120,
        school = "frost",
        damageImmunity = "area",
        copy = rest(CONE_OF_COLD),
        cast = 0,
        cooldown = 10,
        gcd = "spell",

        spend = frostChanneled(CONE_OF_COLD_COST, CONE_OF_COLD),
        spendType = "mana",

        startsCombat = true,
        known = knows(CONE_OF_COLD),
        usable = unlocked("frost"),

        now = coned(),
        handler = coned(),
        onCrit = mastered(CONE_OF_COLD_COST, CONE_OF_COLD),
    },

    -- 8 s on category 19, shared with Fire Blast (wowsims ice_lance.go; the DB2 holds the category on rank 1 only).
    ice_lance = {
        id = 1312002,
        expects = "travel",
        velocity = 38,
        school = "frost",
        damageImmunity = "target",
        copy = rest(ICE_LANCE),
        cast = 0,
        cooldown = 8,
        gcd = "spell",

        spend = frostChanneled(ICE_LANCE_COST, ICE_LANCE),
        spendType = "mana",

        startsCombat = true,
        known = knows(ICE_LANCE),
        usable = unlocked("frost"),

        now = lanced(),
        handler = lanced(),
        onCrit = mastered(ICE_LANCE_COST, ICE_LANCE),
    },

    ice_barrier = {
        id = 11426,
        copy = rest(ICE_BARRIER),
        cast = 0,
        cooldown = 30,
        gcd = "spell",

        spend = frostChanneled(ICE_BARRIER_COST, ICE_BARRIER),
        spendType = "mana",

        startsCombat = false,
        known = knows(ICE_BARRIER),
        usable = unlocked("frost"),

        now = barriered(),
        handler = barriered("ice_barrier_defensive"),
    },

    -- Ice Barrier as a defensive (L1808): Frost's wowsims lines cast it for Frigid Power; this key, on the Defensives
    -- toggle, is its protective use (`variantOf`: the spell's IDs and the belief's record stay ice_barrier's). No
    -- shipped line casts it yet.
    ice_barrier_defensive = {
        id = 11426,
        variantOf = "ice_barrier",
        copy = rest(ICE_BARRIER), -- its ranks (a variant's copy maps no IDs: Spec/Abilities.lua)
        cast = 0,
        cooldown = 30,
        gcd = "spell",

        spend = frostChanneled(ICE_BARRIER_COST, ICE_BARRIER),
        spendType = "mana",

        startsCombat = false,
        known = knows(ICE_BARRIER),
        usable = unlocked("frost"),
        toggle = "defensives",

        handler = barriered("ice_barrier"),
    },

    -- Off the GCD; 10 minutes (DB2 RecoveryTime; the pin's row: CooldownMs 600000, no GCD).
    cold_snap = {
        id = 12472,
        cast = 0,
        cooldown = 600,
        gcd = "off",

        startsCombat = false,
        toggle = "cooldowns",
        known = knows({ 12472 }),

        now = snapped(),
        handler = snapped("ice_barrier_defensive"),
    },

    -- A channel of 8 s, a tick a second (the AoE list's filler: three targets or more).
    blizzard = {
        id = 10,
        damageImmunity = "area",
        damageImmunitySchool = "frost",
        copy = rest(BLIZZARD),
        cast = 8,
        channeled = true,
        tick_time = 1,
        cooldown = 0,
        gcd = "spell",

        spend = frostChanneled(BLIZZARD_COST, BLIZZARD),
        spendType = "mana",

        startsCombat = true,
        known = knows(BLIZZARD),
        usable = unlocked("frost"),
    },

    frost_nova = frostNova(false),
    frost_nova_rank_1 = frostNova(true),

    ice_block = {
        id = 11958,
        cast = 0,
        cooldown = 300,
        gcd = "spell",

        spend = frostChanneled(ICE_BLOCK_COST, ICE_BLOCK),
        spendType = "mana",

        startsCombat = false,
        toggle = "defensives",
        known = knows(ICE_BLOCK),
        usable = unlocked("frost"),

        now = blocked(),
        handler = blocked(),
    },
})

-- The remaining AoE, control and utility spells. Ranks, costs, cooldowns and durations come from the pinned spell rows
-- (spells_auto_gen.go). The Arcane leveling priority uses Flamestrike and rank-one Polymorph.
-- Frost Channeling (bit 19) reaches Frost Ward and Frost Blast; Clearcasting and Arcane Power reach Arcane Explosion,
-- Flamestrike, Blast Wave and Frost Blast (the class masks, above). Improved Fire Ward / Frost Warding's reflect and the
-- absorbs' sizes are unmodelled (no damage is predicted).
-- The Cooldown Manager's items: every aura below carries the buff ID the client links (CooldownViewer.lua build).
spec:RegisterAuras({
    -- Blast Wave's slow on the target (6 s)
    blast_wave = { id = 11113, copy = { 13018, 13019, 13020, 13021 }, duration = 6, max_stack = 1 },
    -- the wards and Mana Shield on the player (30 s, 60 s; the pin's rows)
    fire_ward = { id = 543, copy = { 8457, 8458, 10223, 10225 }, duration = 30, max_stack = 1 },
    frost_ward = { id = 6143, copy = { 8461, 8462, 10177, 28609 }, duration = 30, max_stack = 1 },
    mana_shield = { id = 1463, copy = { 8494, 8495, 10191, 10192, 10193 }, duration = 60, max_stack = 1 },
    -- the buffs (1 h, 10 min); Arcane Brilliance's 23028 is the group's
    arcane_intellect = { id = 1459, copy = { 1460, 1461, 10156, 10157, 23028 }, duration = 3600, max_stack = 1 },
    dampen_magic = { id = 604, copy = { 8450, 8451, 10173, 10174 }, duration = 600, max_stack = 1 },
    amplify_magic = { id = 1008, copy = { 8455, 10169, 10170 }, duration = 600, max_stack = 1 },
    -- Frost Blast's slow (9 s; the Forever-only ranks 1326053-5, wowsims's older data)
    frost_blast = { id = 1326053, copy = { 1326054, 1326055 }, duration = 9, max_stack = 1 },
    -- Polymorph on the target (the client's ranks 1320379, 1324187-9; 50 s at the top rank, the pin's 20-50 s ladder)
    polymorph = { id = POLYMORPH_AURA, copy = { 1324187, 1324188, 1324189 }, duration = 50, max_stack = 1 },
    -- The talents' target auras, shown by the Cooldown Manager, never applied here (their producers are unseen crits,
    -- chills and interrupts): Ignite's DoT (4 s), Frostbite's root (5 s), Impact's stun (2 s), Improved Blizzard's and
    -- Frost Armor's chill (1.5 s, 5 s), Improved Counterspell's silence (4 s: the 10 s school lockout is the shared one).
    ignite = { id = 412538, duration = 4, max_stack = 1, reapplies = true },
    frostbite = { id = 12494, duration = 5, max_stack = 1, reapplies = true },
    impact_stun = { id = 12355, duration = 2, max_stack = 1, reapplies = true }, -- `impact` is a core identifier
    improved_blizzard_chill = { id = 12484, duration = 1.5, max_stack = 1, reapplies = true },
    chilled = { id = 6136, duration = 5, max_stack = 1, reapplies = true },
    counterspell_silenced = { id = 1324401, copy = { 1329553 }, duration = 4, max_stack = 1 },
})

do
    local ARCANE_EXPLOSION = { 1449, 8437, 8438, 8439, 10201, 10202 }
    local ARCANE_EXPLOSION_COST = { 75, 120, 185, 250, 315, 390 }
    local FLAMESTRIKE = { 2120, 2121, 8422, 8423, 10215, 10216 }
    local FLAMESTRIKE_COST = { 195, 330, 490, 650, 815, 990 }
    local BLAST_WAVE = { 11113, 13018, 13019, 13020, 13021 }
    local BLAST_WAVE_COST = { 215, 270, 355, 450, 545 }
    local MANA_SHIELD = { 1463, 8494, 8495, 10191, 10192, 10193 }
    local MANA_SHIELD_COST = { 40, 60, 80, 100, 120, 140 }
    local FIRE_WARD = { 543, 8457, 8458, 10223, 10225 }
    local FROST_WARD = { 6143, 8461, 8462, 10177, 28609 }
    local WARD_COST = { 85, 135, 195, 255, 320 } -- both wards
    local FROST_BLAST = { 1326053, 1326054, 1326055 }
    local FROST_BLAST_COST = { 40, 65, 90 }
    local POLYMORPH = { 118, 12824, 12825, 12826 }
    local POLYMORPH_COST = { 60, 90, 120, 150 }
    local ARCANE_INTELLECT = { 1459, 1460, 1461, 10156, 10157 }
    local ARCANE_INTELLECT_COST = { 60, 185, 520, 945, 1510 }
    local DAMPEN_MAGIC = { 604, 8450, 8451, 10173, 10174 }
    local DAMPEN_MAGIC_COST = { 100, 200, 300, 400, 500 }
    local AMPLIFY_MAGIC = { 1008, 8455, 10169, 10170 }
    local AMPLIFY_MAGIC_COST = { 150, 250, 350, 450 }
    local MAGE_ARMOR = { 6117, 22782, 22783 }
    local MAGE_ARMOR_COST = { 270, 380, 490 }
    local ICE_ARMOR = { 7302, 7320, 10219, 10220 }
    local ICE_ARMOR_COST = { 240, 320, 410, 500 }
    local FROST_ARMOR = { 168, 7300, 7301 }
    local FROST_ARMOR_COST = { 60, 110, 170 }
    local ARMORS = { "mage_armor", "ice_armor", "frost_armor" }

    -- The wards share a 30 s category cooldown (category 56): each sets the other's.
    local function warded(aura, other)
        return function()
            applyBuff(aura)
            setCooldown(other, 30)
        end
    end
    -- An armor: one up at a time, so a cast ends the other two (the Warlock pack's armored()).
    local function armored(aura)
        return function()
            for i = 1, #ARMORS do
                if ARMORS[i] ~= aura then
                    removeBuff(ARMORS[i])
                end
            end
            applyBuff(aura)
        end
    end
    -- A buff cast on ourselves.
    local function buffed(aura)
        return function()
            applyBuff(aura)
        end
    end
    local polyDuration = { [118] = 20, [12824] = 30, [12825] = 40, [12826] = 50 }
    local function sheeped(rankOne, observed)
        return function()
            removeBuff("presence_of_mind")
            -- luacheck: push read globals cast_id
            local duration = observed and polyDuration[cast_id] or nil
            -- luacheck: pop
            applyDebuff("target", "polymorph", duration or (rankOne and 20 or 10 + 10 * knownRank(POLYMORPH)))
        end
    end
    local function blasted()
        return function()
            if buff.fingers_of_frost.up then
                removeStack("fingers_of_frost")
            end
            applyDebuff("target", "blast_wave")
        end
    end

    spec:RegisterAbilities({
        arcane_explosion = {
            id = 1449,
            school = "arcane",
            damageImmunity = "area",
            copy = rest(ARCANE_EXPLOSION),
            cast = 0,
            cooldown = 0,
            gcd = "spell",

            spend = byRank(ARCANE_EXPLOSION_COST, ARCANE_EXPLOSION),
            spendType = "mana",

            startsCombat = true,
            known = knows(ARCANE_EXPLOSION),
            usable = unlocked("arcane"),

            now = fingered(),
            handler = fingered(),
        },

        flamestrike = {
            id = 2120,
            school = "fire",
            damageImmunity = "area",
            copy = rest(FLAMESTRIKE),
            cast = function()
                return buff.presence_of_mind.up and 0 or 3 * haste
            end,
            cooldown = 0,
            gcd = "spell",

            spend = byRank(FLAMESTRIKE_COST, FLAMESTRIKE),
            spendType = "mana",

            startsCombat = true,
            known = knows(FLAMESTRIKE),
            usable = unlocked("fire"),

            now = casts(),
            handler = casts(true),
            onCrit = mastered(FLAMESTRIKE_COST, FLAMESTRIKE),
        },

        blast_wave = {
            id = 11113,
            school = "fire",
            damageImmunity = "area",
            copy = rest(BLAST_WAVE),
            cast = 0,
            cooldown = 45,
            gcd = "spell",

            spend = byRank(BLAST_WAVE_COST, BLAST_WAVE),
            spendType = "mana",

            startsCombat = true,
            known = knows(BLAST_WAVE),
            usable = unlocked("fire"),

            now = blasted(),
            handler = blasted(),
            onCrit = mastered(BLAST_WAVE_COST, BLAST_WAVE),
        },

        -- 35% of base mana, 15 s, on the GCD (the pin's row; wowsims blink.go).
        blink = {
            id = 1953,
            -- a move step Hekili never recommends (owner, L844): the wowsims replay keeps it out of the decisions (read by
            -- the replay only)
            movesOnly = true,
            school = "arcane",
            cast = 0,
            cooldown = 15,
            gcd = "spell",

            spend = 0.35,
            spendType = "mana",

            startsCombat = false,
            known = knows({ 1953 }),
            usable = unlocked("arcane"),
        },

        -- shortcut: the mana it drains a point absorbed (wowsims defensives.go registerManaShieldSpell, less with
        -- Arcane Shielding by rank) is unmodelled (no damage taken is); the live mana read corrects it. Upgrade if a
        -- priority casts it.
        mana_shield = {
            id = 1463,
            school = "arcane",
            copy = rest(MANA_SHIELD),
            cast = 0,
            cooldown = 0,
            gcd = "spell",

            spend = byRank(MANA_SHIELD_COST, MANA_SHIELD),
            spendType = "mana",

            startsCombat = false,
            known = knows(MANA_SHIELD),
            toggle = "defensives",
            usable = unlocked("arcane"),

            now = buffed("mana_shield"),
            handler = buffed("mana_shield"),
        },

        fire_ward = {
            id = 543,
            school = "fire",
            copy = rest(FIRE_WARD),
            cast = 0,
            cooldown = 30,
            gcd = "spell",

            spend = byRank(WARD_COST, FIRE_WARD),
            spendType = "mana",

            startsCombat = false,
            known = knows(FIRE_WARD),
            toggle = "defensives",
            usable = unlocked("fire"),

            now = warded("fire_ward", "frost_ward"),
            handler = warded("fire_ward", "frost_ward"),
        },

        frost_ward = {
            id = 6143,
            school = "frost",
            copy = rest(FROST_WARD),
            cast = 0,
            cooldown = 30,
            gcd = "spell",

            spend = frostChanneled(WARD_COST, FROST_WARD),
            spendType = "mana",

            startsCombat = false,
            known = knows(FROST_WARD),
            toggle = "defensives",
            usable = unlocked("frost"),

            now = warded("frost_ward", "fire_ward"),
            handler = warded("frost_ward", "fire_ward"),
        },

        -- Forever's Frost Blast (a 1.5 s Frostbolt: wowsims's older data; the live Cooldown Manager lists 1326053).
        -- It is not in the pin, so its class mask is unchecked: the Clearcasting, Arcane Power and Frost Channeling
        -- reaches assume Frostbolt's (needs in-game check: learnable, cost). `known` keeps it dormant where the spellbook
        -- lacks it.
        frost_blast = {
            id = 1326053,
            expects = "travel",
            velocity = 28,
            school = "frost",
            damageImmunity = "target",
            copy = rest(FROST_BLAST),
            cast = function()
                return buff.presence_of_mind.up and 0 or 1.5 * haste
            end,
            cooldown = 0,
            gcd = "spell",

            spend = frostChanneled(FROST_BLAST_COST, FROST_BLAST),
            spendType = "mana",

            startsCombat = true,
            known = knows(FROST_BLAST),
            usable = unlocked("frost"),

            now = chilled(),
            handler = chilled(true),
            onCrit = mastered(FROST_BLAST_COST, FROST_BLAST),
        },

        polymorph = {
            id = 118,
            debuffApplication = "polymorph",
            expects = "debuff",
            copy = rest(POLYMORPH),
            cast = function()
                return buff.presence_of_mind.up and 0 or 1.5 * haste
            end,
            cooldown = 0,
            gcd = "spell",

            spend = byRank(POLYMORPH_COST, POLYMORPH),
            spendType = "mana",

            startsCombat = true,
            known = knows(POLYMORPH),
            usable = unlocked("arcane"),

            now = sheeped(false, true),
            handler = sheeped(false),
        },

        polymorph_rank_1 = {
            id = 118,
            variantOf = "polymorph",
            cycle = "polymorph",
            exactRank = true,
            suffix = "(R1)",
            caption = "R1",
            school = "arcane",
            cast = function()
                return buff.presence_of_mind.up and 0 or 1.5 * haste
            end,
            cooldown = 0,
            gcd = "spell",
            spend = 60,
            spendType = "mana",
            startsCombat = true,
            known = knows({ 118 }),
            usable = unlocked("arcane"),
            handler = sheeped(true),
        },

        arcane_intellect = {
            id = 1459,
            school = "arcane",
            copy = rest(ARCANE_INTELLECT),
            cast = 0,
            cooldown = 0,
            gcd = "spell",

            spend = byRank(ARCANE_INTELLECT_COST, ARCANE_INTELLECT),
            spendType = "mana",

            startsCombat = false,
            known = knows(ARCANE_INTELLECT),
            usable = unlocked("arcane"),

            now = buffed("arcane_intellect"),
            handler = buffed("arcane_intellect"),
        },

        dampen_magic = {
            id = 604,
            school = "arcane",
            copy = rest(DAMPEN_MAGIC),
            cast = 0,
            cooldown = 0,
            gcd = "spell",

            spend = byRank(DAMPEN_MAGIC_COST, DAMPEN_MAGIC),
            spendType = "mana",

            startsCombat = false,
            known = knows(DAMPEN_MAGIC),
            usable = unlocked("arcane"),

            now = buffed("dampen_magic"),
            handler = buffed("dampen_magic"),
        },

        amplify_magic = {
            id = 1008,
            school = "arcane",
            copy = rest(AMPLIFY_MAGIC),
            cast = 0,
            cooldown = 0,
            gcd = "spell",

            spend = byRank(AMPLIFY_MAGIC_COST, AMPLIFY_MAGIC),
            spendType = "mana",

            startsCombat = false,
            known = knows(AMPLIFY_MAGIC),
            usable = unlocked("arcane"),

            now = buffed("amplify_magic"),
            handler = buffed("amplify_magic"),
        },

        -- The armors (the pin's rows: 30 min, on the GCD, no cooldown); Ice and Frost Armor share Frost Channeling's
        -- mask bit 19 (their word 0 0x2080000), Mage Armor not.
        mage_armor = {
            id = 6117,
            school = "arcane",
            copy = rest(MAGE_ARMOR),
            cast = 0,
            cooldown = 0,
            gcd = "spell",

            spend = byRank(MAGE_ARMOR_COST, MAGE_ARMOR),
            spendType = "mana",

            startsCombat = false,
            known = knows(MAGE_ARMOR),
            usable = unlocked("arcane"),

            now = armored("mage_armor"),
            handler = armored("mage_armor"),
        },

        ice_armor = {
            id = 7302,
            school = "frost",
            copy = rest(ICE_ARMOR),
            cast = 0,
            cooldown = 0,
            gcd = "spell",

            spend = frostChanneled(ICE_ARMOR_COST, ICE_ARMOR),
            spendType = "mana",

            startsCombat = false,
            known = knows(ICE_ARMOR),
            usable = unlocked("frost"),

            now = armored("ice_armor"),
            handler = armored("ice_armor"),
        },

        frost_armor = {
            id = 168,
            school = "frost",
            copy = rest(FROST_ARMOR),
            cast = 0,
            cooldown = 0,
            gcd = "spell",

            spend = frostChanneled(FROST_ARMOR_COST, FROST_ARMOR),
            spendType = "mana",

            startsCombat = false,
            known = knows(FROST_ARMOR),
            usable = unlocked("frost"),

            now = armored("frost_armor"),
            handler = armored("frost_armor"),
        },
    })

    -- The Cooldown Manager's "Mana Gems" item (1318827, a bag item's use spell; not in the pin): a passive registration
    -- only names its ID for the Cooldown Manager map. No ability is made and nothing is tracked (Tracked.lua tracks a
    -- spellbook rank; an item's use is never in the spellbook): the gem's cooldown is Hekili_Shared's mana_gem's.
    spec:RegisterAbility("mana_gems", { id = 1318827, passive = true })

    -- Not registered (one line each): Slow Fall (a reagent utility, no forecast use), Remove Lesser Curse (a dispel:
    -- no curse on us is read), Conjure Food / Water / Mana Gem and the Teleports and Portals (out of combat).
end

-- Talents: { talent tree (1 Arcane, 2 Fire, 3 Frost: the dominant tree picks the spec), rank 1's spell, max rank }:
-- Forever's tree as wowsims/forever's ui/sim/talents/trees/mage.json lists it (tools/wowsims/talents.lua writes it;
-- tests/Forever/talent_trees_spec.lua checks it and the spec detection over it). A key is Classic's where the talent
-- exists there (code reads `talent.<key>.rank`), else the snake_case of the node's name. The cast times read Improved
-- Fireball and Improved Frostbolt, Fire Blast's cooldown Wake of Fire, Scorch Improved Scorch.
spec:RegisterTalents({
    -- Arcane (tree 1)
    wand_specialization = { 1, 6057, 2 },
    improved_channeling = { 1, 11237, 5 },
    arcane_resilience = { 1, 28574, 3 },
    arcane_subtlety = { 1, 11210, 2 },
    magic_absorption = { 1, 29441, 2 },
    arcane_concentration = { 1, 11213, 5 },
    missile_barrage = { 1, 400588, 2 },
    arcane_geometry = { 1, 11247, 2 },
    arcane_impact = { 1, 11242, 3 },
    arcane_blast = { 1, 400574, 1 },
    arcane_shielding = { 1, 11252, 2 },
    improved_counterspell = { 1, 11255, 2 },
    arcane_meditation = { 1, 18462, 3 },
    arcane_wrath = { 1, 1326079, 1 },
    presence_of_mind = { 1, 12043, 1 },
    arcane_mind = { 1, 11232, 5 },
    arcane_instability = { 1, 15058, 3 },
    arcane_power = { 1, 12042, 1 },
    -- Fire (tree 2)
    incineration = { 2, 18459, 5 },
    improved_fireball = { 2, 11069, 5 },
    ignite = { 2, 11119, 5 },
    flame_throwing = { 2, 11100, 2 },
    impact_talent = { 2, 11103, 3 }, -- `impact` is a core identifier (tests/boundary_spec.lua)
    burning_soul = { 2, 11083, 3 },
    improved_flamestrike = { 2, 11108, 3 },
    pyroblast = { 2, 11366, 1 },
    wake_of_fire = { 2, 11078, 2 },
    improved_scorch = { 2, 11095, 3 },
    improved_fire_ward = { 2, 11094, 2 },
    heating_up = { 2, 400624, 1 },
    master_of_elements = { 2, 29074, 3 },
    critical_mass = { 2, 11115, 3 },
    blast_wave = { 2, 11113, 1 },
    fire_power = { 2, 11124, 3 },
    combustion = { 2, 11129, 1 },
    -- Frost (tree 3)
    frost_warding = { 3, 11189, 2 },
    improved_frostbolt = { 3, 11070, 5 },
    elemental_precision = { 3, 29438, 3 },
    ice_shards = { 3, 11207, 5 },
    frostbite = { 3, 11071, 3 },
    improved_frost_nova = { 3, 11165, 2 },
    permafrost = { 3, 11175, 3 },
    frost_channeling = { 3, 11160, 3 },
    improved_blizzard = { 3, 11185, 3 },
    ice_lance = { 3, 1312002, 1 },
    arctic_reach = { 3, 16757, 2 },
    ice_block = { 3, 11958, 1 },
    shatter = { 3, 11170, 3 },
    improved_cone_of_cold = { 3, 11190, 3 },
    cold_snap = { 3, 12472, 1 },
    fingers_of_frost = { 3, 400647, 2 },
    winters_chill_talent = { 3, 11180, 5 }, -- `winters_chill` is upstream's (Engine/Sim/Scripts.lua)
    ice_barrier = { 3, 11426, 1 },
})

-- Pack from the talents (Engine/Schema/Selectors.lua; after the Hekili classic branch's pack selectors). Fire and
-- Frostfire are both Fire's (the tree with the most points): wowsims's Frostfire build is 0/29/22, its Fire build
-- 16/32/3, whose only Frost talent is Elemental Precision; Ice Shards (5/5 in the Frostfire build) marks Frost as the
-- second tree. Any other Fire build runs Fire's default, Fire (wowsims.com).
spec:RegisterSelector("frostfire", { spec = "fire", pack = "Frostfire (wowsims.com)" }, function(tab1, tab2, tab3)
    return tab2 > tab1 and tab2 > tab3 and talent.ice_shards.rank > 0
end)

-- (L1808, owner "Setting per line") the health threshold of the packs' Ice Block (15%) lines (the recipes'
-- `extra`, the def-int-beyond-wowsims review's defaults): a 1-100 slider on every spec
spec:RegisterSetting("ice_block_health", 15, spec:HealthOption("ice_block"))
-- DEFX: Ice Barrier (its defensive key, 60%) and Mana Shield (35%, physical damage only, shown with 40% mana or more)
spec:RegisterSetting("ice_barrier_defensive_health", 60, spec:HealthOption("ice_barrier_defensive"))
spec:RegisterSetting("mana_shield_health", 35, spec:HealthOption("mana_shield"))
-- (X4) Shatter Curse's threshold: every pack's low-health line (translator rule 13, Protection Warrior's 50%), every
-- spec, shown to an Orc alone (L1839 (b), the race its `known` reads)
local shatter = spec:HealthOption("shatter_curse")
shatter.hidden = function()
    return state.race.orc ~= true
end
spec:RegisterSetting("shatter_curse_health", 50, shatter)

-- The priorities, written by `make packs` (tools/make_pack.lua) from APLs/packs.lua and APLs/*.simc; edit those and
-- run it, never this block (tests/Forever/mage_spec.lua checks it matches). Each pack's .simc is generated from its
-- wowsims recipe (`make wowsims-packs`, tools/wowsims/specs/mage_*.lua).
spec:RegisterPack(
    "Arcane (wowsims.com)",
    20261204000,
    [[Hekili:TZvBpUnUr4Fl5lU29sT9UztUKG4aKI2R9kUCO48bCFZYus02Sws0qKED3ad)BVdPKLfPi1BR9UYBZxwSRi5mpZqYHdh(GD2nZ(9zt9rC8SF92X3(UBUD8DJhpE2u(dBWZMUb5TgTe(Liui8ZVe7HIWhM3FhDhJeYg6rdhi61dbuKVqsUBjb8FoAMRrHY2G9Mn9RF5F83)iskQztxr89Xj9hZ8SOIpEyoFf8X0VnAbngFpo(WCF8c02a(H5F5F)lhMdFg(TJcylzKqFSrHGfmYFdBeAta8dz7dHFF4)HrJg8Aq2XOiwaaxF43PcDryhMJ89Pr)j4xwJFGn8W8)gIJ(Obm0)R)8VdczfNVH9XrJws4R26kG9iTUoaKjav0DUUV5U3FR)IfFae7VanfqIwkGFqamIdZ)A8VrJiCHUpAnFfSHdZxUL4JtTZ)G(hhM)tjsgeZVHia6XrE0TrCCSa)rWhces)V8UXhM7szmm85TmCQ3CdjksyYGKMcWe8MOqPAcim(qyAnMUGeaZripoHgXgUjgdMLlIpbaveXffq(g(1KftedZji1qC8OXBy4EHOi0WvKpnr(lHO)7FE8W392d)Rcs7hMmcFp1dj(CrPj6fyIgf3Bg3JtxUmadUBAGpDxeZS83qdEieG1khyQETZnfvtwpmlGKvnoHegdCjSIJNUbhbO0D7Ifdt7LJlkog60WTB6P15tIQu1TlgXxzvxQFewRhe4qIew4sCV(VkKEp899jIFyEjo0dX4tgpWSUxetzCxAa)8O4mXvHwjXyybvWzsPPsRCDUcJ8dHoaBxC8wHIxIFnS7WHUyHZsp)j3yEuXWOaG8GdaedR(zBzCerSXQfZSzdUzMBPtUNJnRxMTOTCJ5tY2XkNQAZYYsNNEk3690THd0eXd89buV1cvb75caJFDeSsOx6FSXJ)PjmmNdcKnmR7ojnxquW0ibh7aN9JJyK7XnqS6dnvfG5KAh56vIW2)k5AO8FF7gfZtSy3HTIGd8RhsYnGJ6prj5AizrkSlcgQta9ZtUBCPBBOWj6XoCrmm(Kt7Iy0aQ5DqSvioe4ZXBBmRMEqLHyyYj5lmoSDsnoA9eFUHBr4jHdKXGAP8pjbdQ4yQtIv6fvqIVvU(gKsHDTor07rwdIjA8yCWSfFkbcDHWZFdf7BiaiKdEV0TBjb08cWIijsGaluuWsaKOoJhtwBiwVusf25EAeh382ZqtCsiSCIe5H)8K3RUqIsneVkjxsa3IVcbu8fFuglAhIWDGuyDiHaG49EvF1rUdj7CVIF1zbjIWwnWKufE140oui4vUb3OtrUOgrJIVQb1SzQM6jS8z(oAMS1pKacgdkRl7CoHYZTF5KKDerJnS4zdDhoUy0INnxLleCM3txkIeoCejU(WEBPezzHMmG6G6Nw0tOPwVTmkjB1ZEBkhVgJzWvPfZPGNiYVZn)AD6n5acD8puK3T5KHfT8clMOQqAvY9DoJuDvmhfGJ4htiBioc5ga3zSFFuUe)LjDKMqKpwo5N77qsS7Z)vxchRNzB29hSMxt3XpPJ1mFfSx4EX(2H3O4l1LEaDNHLhD(J(YJZmtUVCAvPjghY97t3U3u(JV8MZvLc4ga5RM6N9B)2HmpT7uBi3erZ1SacDi7QDLLOdzaLuSJxYzmNCf0IRcTKH8lWqjISLeDq5cWE0yVoDoeji80XdYbNE8qcktk4g2FV8pKZPgBqM)GAlMUBW1C2JxqVJOiIbiiV8USFjdKpfEKRHIhrPHkvjec87K8NoIhk91INgFI2RJKv42pn5MX6()cpqeiv82y8AuX7z23Y1133hz4(bjj7F8HwuBtE9WbfwmycmWmff8xBJFORaiCmdhVgAVJaOyQR8Y18vYngRedPJanbkG7YfY6i4P86K9Saj57SSeh2rGJ(HMlOEBzj4XwX66BrSnluVLJah0SsHL92zf9n7lZ30axtwvAYQWrHkCLmxiUSpCrF9whSpdKwgyBncygUTd98ojQuGOguV2ZOwR71GAPklENL6xWMwQY8cTHVxFn14RslLxQMirWOCjbe(dNQQxJU(CTrKX85sAIegUncGGZcixhxK366Db9ZKcSDFQZK4ljj8ZHggMLj4KcefQFYZ8lyxXsY3W(5E2fL(M(OlvgG8KU(bf(5iEf74TB4oQ5I(5jF4dkbrnO0JrqvAkx4ttdPHMfeY0WaUu2AjaFFz(HxLf6wT1Ky37lyaLmBnB69q(RGI0ydR42dmbPzZmh4p(vjHCt37p7VEK8LZMQaJzt9IHK8IjOztBO73goNXb4PP78E3zt1CVNG2j8NhwnFv2Z3YmHX)MZPXx2YUhZ6UgSWdSjUGv1sgsx2klVt8dmVnOk2s5jOP1oL6FuLDd5pOPjRJAtNyu2vAwpfI7olItldz7sRT8nuO83wUYL5yvPMRxEnLL(MakVZcuYsR4mJJc5YiaXpAdePzECUXGw18fq49wGqg3eZJHQPEMoLgfQ4dLPcDEk2c11cQoAMRJcWEZylOnhLfBggBjjiLGrpqM2YbvspwwSH8SMueFu8dBXXuy)yZSvteNuQl9Oy5UBTaoz6oh1iBMMlYPsPE1d3vMEtIvQhaVEQ(0yZRD94D20EE(yMx3QmXukYsJBLNAM2JDyMIMsPBlG0roBwYHmvXDtP8TfTjh)lRqffdQ1cwDkXITWsYk1BhfDQk2NBWYmtSf8Q2NUFrTUMDALLA21yFunicQ03zlPXtvJ5QWT1Uh8UoEmThax600pdXweU81gVt4gRK9OTJ(OsNITu2RxAUpHoHQwlzk55siwQ04R7jU6LNUt4qUeCov6vQ4MpVicmRkfTR(DRTexEzSP4mXtvJevv6(SEvrn68Cv4cpduyv6uSLoz(xZ4QWHy65xkJCRMz3Q0NylT2xwluufJxkVxL1lZwoWvxuLUKHxpgXknyRjUwDPS6swSPcK9gB1O4QEYuAz2ss8)lUUrn4xR0jzRA1VKdMDK5TshGT8gtE64RcZUbCY1ojllHLLs)ufzx(Ii)6lJNZwILzSh4QWN1mU82EVLTmoVMkAiLgkTf9mfZd(ArR3CfWwJQWjp5VtY)lTo9UOGwVtp9mB1hiHNW5rLvklE25SOeO6PvzdON4q8ZiyRBD4oXV4NrWw3hdYe3JFgHDDRSvgVKFgXADF5jB1L9jgU6hFBdUh5Z8Ziu1pV8eqUquyUkomxsYos(vN(CV3PF0vBkmBzmaUvuGwImBLSWwPbBn3OFuKJ(XWo6lk9OlLF0ch8BR4zbRO2RNt8iHZJ5L2AlykEpvjuSvFHuSFHatEPRahRffO6s5utS0eAyxAPzEBL3nV2y1ys6jnvG(XsvB7wXvxvOhRMTDpZQUp(JvVpIBP94unxEGqY)uhN9DQvQP0VtTYVtTYSJxQIALLW9mT)5SkgTTKISYoEl76fYYkPgR3QJAE0sDxGidQG2YxrHRC8pXRHtFomVF6)GNt6WS)3]]
)
spec:RegisterPack(
    "Fire (wowsims.com)",
    20261204000,
    [[Hekili:1MvBVTTnx0Fl5lEXygYVeNUMG4c0HT(SoSwma1plAkjkBntjkqsLm)ad)BFxs9g1B2w2TiabwI8EohsE5L8y7m35Bo2(yjX5RlMT4DZxmB5SzZCSL7tio2jyVD4nWhIXrW))uiNCC99VXEtegjS8yrJv9zpLH9v44MgsLFo2XTtifjeph7V8X)3V)CaaKJ92qFFswVjcVoH)5JRLBHxM)UPbmo5vc)4AFsaoLkpU(J)9FDCn86JRZdpnCQIjX0iq5t9tetXjuXuFcjr1dl4jR)rWIhpbWMJJfuqQ(WNzkUcfhxJ99zX)e8HDK9cRJR)nSe)ChA4(V85VbGSvkteppD6Mq52uxLSN2ORJbmbPIx66(WY3VWpi4jlyIJZccPW8a2tgYIfwjCceSlwUAlb7hHfscxG82I5BitsfeeliaTXZF18J)zRy(5vtt2ZzUuiSYMxf6rqUuM3UjHbkuPYTw7IzVfpk)Hep5lReePmmEJWQS7OSMlbcqx3gMZdjCem7tIfHVsgaSndnNIr3FxghM9kdSd35Mgeu79PjJn1ueogJeBdju)ltjgbuWFgjgnaKms9OkueL9HvlNzYzcJUpIXt2IGKNDO5tyqgkhjvRsYvZv6qL5Hemkdv2zteeBXsyPf5LYfx4myTq6yXj7ncjlUrMYLbVr49ao0nyWOEZ1IFfcDqHhlnwLTNqO02eKn3A5bP2ak1IdtPOShr0qHCIQq1kYRmpSwRqWL5xLBpYZU0RXu2lTA2JjK1sZkBAsaZlvKjQ715nWqrPjuAILqcvlx9WO28r(xIxQQB1qvveevF)Qk5WJX92Mt0cnr37t0CPd41uAmHJDdPHY9zC(YJh6VhCseomw8YJJhDwCwEOq7zQWq41uojLt2HBVoDg8x9OjiqDgMpkiLV)wbcYBi8DGkVrGGLlv4iy)mcddF124Besv0HssK4gXrvJpv092VbbKUo3gs0ncdm9GJZZEZYrZkJA(EOo6H2VSiFmprRwBQn4Jl3)uRPU3cL3LOqHaojvyU9mRQEwd6JpGftqrn3a6cfqQvLOAxzEzcpgJ6dFWSL8bXhwzeKcPSrq7TZ1yLdLxCzuz5jfAG9X6pRp9L4ps)qyuuAmScGcaSDHfHtn2Vn0uhYsXXEKBbhRYcVR4WnyquYEOQCmjBcwVIqG8QnH)FI(u28zVA9nBwFChyQk8uvyxDCbpnrI061406NEklHSFWhbxA6vR51BA8HYuGUczGYF84rTd4MhtNqGho149UYC46TQEA)4dTekm77yd3Bvaa24s8QdzfQ76xkB4HVQDrqIXUuIVZVwCJwh7A05y7XHAH8qSJ9aNoDKGmAWH5SLJDJPRkjuPtt6hE2Xp(0d1G8HVNdYtLUCl5lDKWaAxQSXPnLDQmIshgMk98xGSPXKUsiQrrt3gxbDxHHLUDS01cBHyn8DmmjELozuAzzdTurBhgxQKAtJpo2MoFul5W)ESNXzndmdBK2L3hfvVRbvg3OrjMsQnm3mmIB7ksr7VmaAR88mCMB5xsr(7VqYn9tzsDDNukeFQ3KHEnoDgNtgQOH7SSJpqzFzsv1Su5oZ6xgxJplJS2IwDS13omppDEFfOQULNUBnlYyEgY5St94HVB(YoHXmJ9y62khNl0dGMfE6lJjZtN5a8Sgc043SysF4xz3B4C0SOsVCu6eC4CCPvt6YK4Wz7slIu6FC4uC5LkkSwoCoAw8OpokCDoygw0SUqbIMMdRVRSBJO)iCIQfyZ6ivsPhhOTgdfo4QxGArFxVPWRzNLQB5E9kSVQzVV7RKxJr1LM78lfyHb3w3S4YTuQjOV7s0AE72OP5o)cAkTeFBeivFt)5Fj9DDZ4tC)Hg)gaN6sVvhZL9NnovULXDS)dYoyx1X13)P8FlcDZo)3d]]
)
spec:RegisterPack(
    "Frostfire (wowsims.com)",
    20261204000,
    [[Hekili:1IvBpkUnq4Fl7xOGkk8YYE92vlv6QAV2RQ3PkL7ZX4K4aU4ehz7SBPcXV9o2bcoMeGSCNwPvjXEEEgpE845HGjbFnWpgRibFz64PVBY0XZgpECGVAtojWphhTgVeEidNc))JcUuLqfKDl6)k)vjnv6fXthON4gghhRblSGYuFkliSrCL5KOa)p)HF)3EsduG)kACmPC2ezu7C80UfQvWh3)TrjCb5fIy3IyscUGP2T4d)9FTBb85DlSXOGosZPCukSqgfNlhHZzG5jHEWdE)JKNnyiGTaNjzG)gdpZ1CrL7wGJJ5z)a8WAYgP3Uf)kwHFQbFO)N)0xbqwPu5YNgnAjvTQiu72JCM6aatWvXZcdVF27NgNK8Ohe9e8ekdcg4ifLNj9YfeW4qSA(kcooflveHefTclwsgwijiEscAzu88j7(ZtS5hNpkFJGhYaZQgEonIGcz8O1dPjAuzQvERZ4VM1B)l5rQNNljkfnBP0RA6OYHRacq3mgwiOebcI(Kmj9fshG1109u0R)DLCypRsW2ExyrssTVxKpW2NsXzyKCfLWIVopXYGd8xsI1aaj90VQnfX4)88zJT5mNZ2KYf5RqqYZA0KHCidvGu6Dj18jA)qN0HKCghvnzBeKRWkyRffviKxzeSMjnS5u(fPIN5KPCDWBzElGdtdwm6V8wX)icnqreVitNTNtyStjOm26fbP2ak1SdZyOYxrmQunuxYAo5fEe24RGXv5xvhp2NDz2Jz8Npz4iOosT0mzexeTAycpQqoFQb0(XetEJUEd6LcwgrGdPmQAJNub1pF(HTTpdbjftZKp)WGExeNzBp4)LEHh5Fjrf64WGA(iPqqwJpn2Db8N)GniWzFEmkPqS5wbc2ljI1GxEJab7jAZrWzmegw(6Jw3iKARPksQ8gXXuYyjj9gHPkVBF(LbH(gaGZj6nAur(EdVV3PjZhZhSr1W9jWU3TYwQVybIQj6Rm3NOnTM5hUlffYzkxGdHtDA4o4m1ND5XRtqtpuvXrZKJXMNnx4qI7zEHMMwKbrkucWri4x24ajayOcvkvkHloL3iA67vy4SiYTGJxvTM5c4sBeJSbkeLrkR8yI3ey)Fj9)iMlw2hXQn3Ya2GgWuFUUQwwv5hDLsrrUcz8BRlQE8XYAtTtspOFHx8MuFObBRQr2KjDCzmyqVtn4B2A7mo62ZTUVlIZzXWtoJQFBZGTN4WWUrGp06Mea0Pzw99msDpVvUp8YxmTutYWHmsCWVCOPUa)A0f4hjGspckoWVJH1af4gTWXrhX3ei1Z03oug47elR5iDpF57FcJE5E)3NL75sHULCOgsIGvHslXXOv5CzjvnEB7PxUVk3(1pxssJnH)gO7n0hFZnYFUTyR2X7Ml(gBWx7lZC8LJ02q)8hDvx9ab(2cc0B5W)EOL1zT(672kTjjbAQENdvwDNODMkQT65VBeFQybnT)uhO9OuGUZ8jYi0K)(RKCBzg2uxxGHgXhBnzOv9exqqHLx4iAP8kfu5V2YXIB6CNXT7gxu5WdB)Mjb5mAqSYLnJzvtwVaCl412otP8f7f4fBI2GVB1U2W)OYMUZHBrQw5Os0t35WT4tBC0KEOUZMB5O2yRsQu3P4AldDqfv3zWTIJ1zJ3I6jRk6hgTkx2udFIBvMJeEwDvhb(OOmhKDR2uzqnHvMB3DRiyJTwxMTBDo9zgWARDKkbBNCl41lrYqqBnJ4OK7wPPT2iQK4DBeO0)yT7)DwBQlUZCxNZpJ75Aq7yAx5F(4c1kUiW)piRHS)Dl6)X9)CYMHd()p]]
)
spec:RegisterPack(
    "Frost (wowsims.com)",
    20261204000,
    [[Hekili:1I17VTTnt4)w6xYIXmK)rsABcQcqh26EBXAXaC)SOPKOS4mLOajvYCXG)BFhLKLOKPuKvE3xsKOU755iVFW7S3kVV7TjeRiEFB9Y1VD16L3UC5sVnQdzeVnz4G94DWdP4e4VFsWLQJBV(z(ZsAI0jGNmtl0bghhQbYpNYuFo1Z3kMYmsG3MV(XF)3EisJK3MyAyiPuCImWobpCCRkMCCB1AlI4cYteXXTHKiCode)J)5FCClS8XTN0pNUqtMCrcy9lcZKlWzmqv9NDGhD(ljpD2CazbovYatneEMRzIkpUfhgYt)j4H9KdsNJB)vSc)Gfl46V(5VdGeRuzYhwSyhvfN7Rn6fDeDgGjyx4B99V523Vomk6Eh4GtWJOm4CfhOO8uPtMGak7JvUXeCycwQicjkigl2rMNljiEueAxqO7QJF5mD(z3f0acYhleuIyonY9n(5rrogl6KNzxXIdgFoCyE6ZUfQX4b71ibMdtf7SpL)C6vvVKfO(GRKOu00DsNAXrLFUgO2MfcCAKuj9jYfaBxvRO4QRFtjhT2IfG9p226ZmTPeCkgjJPew44SedfoXFjjgFai5k9RAvrm(JU3U0KZmo7qcxKfJGOU9OvZ5qGTaP0UxL7kTDOJxrsoJJQf2ebzmwbXeOGCHCKNGTuXIZPCfPIN2jeBCWBOEpGdIbBg9ktf)geSqrappvNMKrySZjO8S1jasLauAPhMXqLVIyuPAUUeNBHZuX5mzP3O2x(b37m1MKli7XNZxrereqLoXLhHkR4yK2b6cPj8quuU4We1h(grSheAA6l4(ATqqWhclcI1XCtdjTsufjron1loS3rsMM22DGyErEHEDOqbjLKqjYhDVPDidKdltXzNtCDjLaDanWSw2QAkbqyri8q7VjijyAkqX7M1MJgzMhXdYLLeesk2BpttRQTtzmhPcUNTDaMU0fdNgqmv(A7NlLQVQPEyD58kl)SLj)njixNrmBwpfQRODDJ3qq3rdH8WNHIPvB6p0(C98Br0lsfeFWvvxDRqkuiU4LIRmiHxv8cnjjpLQoGIa59H9uRsFbCiw91II2AaXHYbtbPYLzWn6f1KAadPdLn5bYRWqaqcvkHB4LtHSMBQBkk5kG(cad4aeXNsSjHU20t8aCr92IGmrEMc1Uy2JU3FFJYqkJBFHRdeW9Ozxiag9f0Ezq8FtU5DZSzQwc1hULPsv9z0F8dSi84x82a92jHp1PrxD5iPUFyqb4FFROjBsk2Nrc9(fVnbcOQPGI1nmp0HZPodbnm2wEBkmynSkG4xn21ET2aFthGn8hAjmmTkpMj3d5REzNLM(B7DFzZh1E3uTE9(zTgW76a4jfo5obzGjsAYKS54oPtR0qBEbZmVsqns9AWPovTK8QjAgI56(SnprE52O62EUnB2Yjytp3tGUj02U9(2TfnEYyn6((YmXj2p)WHMwAFVXu72(V3gZ()RY66lkTvB8x2o12eaAQE7itWnAX)Yi(8zd00(UlG2Mo)VCMpBQbn5VFKKBovHj1TNNqJ49demyo9Gb2DACT8(cu5pXIr9hDiXYrAVLZJ8Yv)HkLAy7wDPpyBgvz0q3TQsVqxpfZOHES3izBaNrts3K7(iPE2NrJC3u7(q(0yrJg4UjYnQPHS1yqJmku33Ig5XMR()9EaExrr)vDtxBaFO5OgtBtR6pVDQtzn4ywVy7wR7MQ315BF(Rr04Z6(6LO2qlKQV2bona3z3ZDbZYuqqFxHxoz3Rg(UjUM2F5uAVgkgE0VcdOVRU7ml4RXkkBtS(xU1wJIdCDANFr5r2d4l269aDNzgHvy64CvmhG8)r2tz0JBV(tv)a5fF27Fd]]
)

-- (1.0.0 settings) each priority's stable id: the store keeps its setting values under it, so a renamed pack keeps
-- them. Hand-written, never changed.
spec:RegisterPackIDs({
    ["Arcane (wowsims.com)"] = "mage-arcane-wowsims",
    ["Fire (wowsims.com)"] = "mage-fire-wowsims",
    ["Frostfire (wowsims.com)"] = "mage-frostfire-wowsims",
    ["Frost (wowsims.com)"] = "mage-frost-wowsims",
})
