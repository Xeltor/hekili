-- Hekili_Rogue/Rogue.lua
-- The Forever Rogue (Assassination, Combat and Subtlety, one spec a talent tree: Hekili:NewClass): the Rogue kit with
-- Forever's spell data (ranks, costs, cooldowns and durations from the Forever DB2 at build 1.60.1.70338, wowdb; energy
-- costs are DB2 points), Forever's Shank, Death Mark and Mutilate, energy and combo points as the Druid's cat has them
-- (combo points plain in combat, measured), Adrenaline Rush as a regen multiplier, Stealth and Vanish from IsStealthed
-- (unprobed, so the belief also models them from our casts). The defaults are the "<Spec> (wowsims.com)" packs,
-- generated from wowsims/forever's Rogue APL and this fork's leveling and PvE extensions
-- (tools/wowsims/specs/rogue_*.lua; no in-game check yet). Research: docs/research/2026-10-15-forever-rogue/research.md
-- and the class-completion research §2.
-- Talents: the DB2's Classic nodes and the Forever-only ones this file reads, as the 0.7 re-pin's rework left them
-- (wowsims/forever at 4b0030a44b: Venom, Cutthroat, Thousand Cuts, Murder gone as they were; Shank, Death Mark, Boot
-- Knife, Flash of Steel, Composure, Blood Splatter, Quick Getaway new; Improved Sinister Strike is Efficient Strikes,
-- Improved Eviscerate Coup de Grace). A modifier is the rank curve wowsims/forever's spell store states (the
-- generatedCurves of sim/core/spelldata/spells_auto_gen.go), else rank 1's value x the rank.
-- Credits: Hekili (registration API and pack format; the `stealthed` table and the stealth-breaking runHandler hook
-- follow Hekili's Classic profile, origin/classic:Classic/Rogue.lua). wowsims/forever (MIT,
-- ui/specs/rogue/dps/apls/default.apl.json and sim/rogue/) is the reference for the priorities and the Ghostly Strike
-- and Preparation rules; no code is copied.

local Facade = Hekili.Client
local UnitClassBase = Facade.UnitClassBase
local IsSpellUsable, GetItemCount = Facade.C_Spell.IsSpellUsable, Facade.C_Item.GetItemCount
local L = Hekili:GetLocale("Hekili_Rogue")

if UnitClassBase("player") ~= "ROGUE" then
    return
end

local state = Hekili.State
local max, min, HUGE = math.max, math.min, math.huge

local function plain(value)
    if not Facade.issecretvalue(value) then
        return value
    end
end

local STEALTH = { 1784, 1785, 1786, 1787 }
local stealthCue = { action = "stealth", ranks = STEALTH }

local function hostileTarget()
    return plain(Facade.UnitExists("target")) == true
        and plain(Facade.UnitCanAttack("player", "target")) == true
        and plain(Facade.UnitIsDeadOrGhost("target")) == false
        and plain(Facade.UnitIsDeadOrGhost("player")) == false
end

-- Stealth is self-targeted. An attackable mob can prompt preparation even outside opener range.
local function readyStealthCue()
    if
        Facade.InCombatLockdown()
        or plain(Facade.UnitAffectingCombat("player")) ~= false
        or not hostileTarget()
        or plain(Facade.UnitIsPlayer("target")) ~= false
        or plain(Facade.IsMounted()) ~= false
        or plain(Facade.UnitOnTaxi("player")) ~= false
        or plain(Facade.IsStealthed()) ~= false
    then
        return
    end
    local rank = Facade.KnownRank(STEALTH)
    if rank > 0 and plain(IsSpellUsable(STEALTH[rank])) == true then
        local cd = Facade.C_Spell.GetSpellCooldown(STEALTH[rank])
        if cd and plain(cd.duration) == 0 then
            return stealthCue
        end
    end
end

local recoveryDisplay = { upkeep = readyStealthCue }

-- The class kit and one spec a talent tree (ids the core's: Assassination 100041, Combat 100042, Subtlety 100043; the
-- client's one pseudo-spec, 1488, only keys the legacy profile the core migrates). Icons: the DB2 talent tabs'.
local spec = Hekili:NewClass("ROGUE", {
    supportsLeveling = true,
    specs = {
        {
            key = "assassination",
            name = L["Assassination"],
            tree = 1,
            icon = 132292,
            role = "attack",
            nameplateRange = 5,
            package = "Assassination (wowsims.com)",
            recoveryDisplay = recoveryDisplay,
            fillWindow = "energy", -- the forecast window reaches a full energy bar's regen (upstream Hekili's)
        },
        {
            key = "combat",
            name = L["Combat"],
            tree = 2,
            icon = 132090,
            role = "attack",
            nameplateRange = 5,
            package = "Combat (wowsims.com)",
            recoveryDisplay = recoveryDisplay,
        },
        {
            key = "subtlety",
            name = L["Subtlety"],
            tree = 3,
            icon = 132320,
            role = "attack",
            nameplateRange = 5,
            package = "Subtlety (wowsims.com)",
            recoveryDisplay = recoveryDisplay,
        },
    },
    gcd = "totem", -- the Rogue's own GCD (a wait, gcd.max of an off-GCD ability): the 1 s of its strikes
})
if not spec then
    return
end

-- Rank IDs, lowest first (the DB2's).
local SINISTER_STRIKE = { 1752, 1757, 1758, 1759, 1760, 8621, 11293, 11294 }
local BACKSTAB = { 53, 2589, 2590, 2591, 8721, 11279, 11280, 11281, 25300 }
local EVISCERATE = { 2098, 6760, 6761, 6762, 8623, 8624, 11299, 11300, 31016 }
local SLICE_AND_DICE = { 5171, 6774 }
local RUPTURE = { 1943, 8639, 8640, 11273, 11274, 11275 }
local EXPOSE_ARMOR = { 8647, 8649, 8650, 11197, 11198 }
local KICK = { 1766, 1767, 1768, 1769 }
local RIPOSTE = { 14251 }
local AMBUSH = { 8676, 8724, 8725, 11267, 11268, 11269 }
local GARROTE = { 703, 8631, 8632, 8633, 11289, 11290 }
local MUTILATE = { 1310707, 399956, 1241582, 1241584 }
local SHANK = { 1329283, 1329549 } -- levels 24, 44
local DEATH_MARK = { 1316709, 1325756, 1325757, 1325758 } -- levels 40, 48, 56, 60
local VANISH = { 1856, 1857, 1285372 } -- 1285372: Forever's "Rank 3" (checkpoint Q12)
local HEMORRHAGE = { 16511 }
local GHOSTLY_STRIKE = { 14278 }
local ADRENALINE_RUSH = { 13750 }
local BLADE_FLURRY = { 13877 }
local COLD_BLOOD = { 14177 }
local PREMEDITATION = { 14183 }
local PREPARATION = { 14185 }
local CHEAP_SHOT = { 1833 }
local KIDNEY_SHOT = { 408, 8643 }
local EVASION = { 5277 }
local FEINT = { 1966, 6768, 8637, 11303, 25302 }
-- The poisons' items (ItemSparse), best first.
local INSTANT_POISON = { 8928, 8927, 8926, 6950, 6949, 6947 }
local DEADLY_POISON = { 20844, 8985, 8984, 2893, 2892 }
local POISON_LEVEL = {
    [8928] = 60,
    [8927] = 52,
    [8926] = 44,
    [6950] = 36,
    [6949] = 28,
    [6947] = 20,
    [20844] = 60,
    [8985] = 54,
    [8984] = 46,
    [2893] = 38,
    [2892] = 30,
}

-- Relentless Strikes (14179, rank curve {4, 8, 12, 16, 20} % a combo point to restore 14181's 25 energy; wowsims
-- rogue.go:107-114 ApplyFinisher: chance x points, one proc, only on a landed finisher): the energy only when the chance
-- is 100% (rank 5 at 5 points). A lower chance is a random resource proc, never an expected gain (owner L1397,
-- 2026-11-25): the reads find a proc that came, and the belief's `mayGain` keeps its regen pins from learning one as
-- regen (L1832, cp-fact-4). The belief takes the gain back when the finisher is avoided (its `now`'s gain,
-- Families/Now.lua undo). `talent`, `gain` and `mayGain` are the caller's: the sim's state or the belief's (a
-- `handler` passes no `mayGain`: the sim books nothing).
local RELENTLESS_ENERGY = 25
local function relentless(talent, points, gain, mayGain)
    local chance = talent.relentless_strikes.rank * points -- 4% x rank x points, in integers of 4%
    if chance >= 25 then
        gain(RELENTLESS_ENERGY, "energy")
    elseif chance > 0 and mayGain then
        mayGain(RELENTLESS_ENERGY, "energy")
    end
end

-- Improved Expose Armor (14168): the energy curve {-5, -10} by rank (the old rank x 10 priced rank 2 at 5, not 15).
local IMPROVED_EXPOSE_ARMOR = { [0] = 0, 5, 10 }
-- Efficient Strikes (13732, Sinister Strike and Hemorrhage): the rank curve {-3, -5}, by rank.
local EFFICIENT_STRIKES = { [0] = 0, 3, 5 }
-- Composure (1329265, the rank curve {-5, -10}): joins Poised's own discount, on the abilities the buff names (wowsims
-- poised.go). The -10 is the cost modifier below; this is the talent's part, a cost step the abilities' `spend` takes
-- while the aura is up (`buff` and `talent` are the caller's: the sim's state or the belief's). `mult`: a percent cost
-- talent's factor (Dirty Tricks). wowsims applies the flat modifiers before the percent ones (core/spell.go:1056-1058),
-- while the core's Poised -10 lands after `spend`, so with Poised up `spend` returns (cost - Composure - 10) x mult + 10.
local COMPOSURE = { [0] = 0, 5, 10 }
local function poised(buff, talent, cost, mult)
    mult = mult or 1
    if buff.poised.up then
        return max(0, (cost - COMPOSURE[talent.composure.rank] - 10) * mult + 10)
    end
    return max(0, cost * mult)
end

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

local function pveInstance(instance)
    return instance == "none" or instance == "party" or instance == "raid" or instance == "scenario"
end

spec:RegisterStateExpr("rogue_alive", function()
    return plain(Facade.UnitIsDeadOrGhost("player")) == false
end)

spec:RegisterStateExpr("rogue_pve_context", function()
    local _, instance = Facade.IsInInstance()
    return pveInstance(plain(instance)) and state.rogue_alive
end)

spec:RegisterStateExpr("rogue_can_recover", function()
    return state.rogue_pve_context
        and combat == 0
        and plain(Facade.UnitAffectingCombat("player")) == false
        and not moving
        and not stealthed.all
        and not state.rogue_incapacitated
end)

-- Unit tokens keep this scan useful without storing restricted GUIDs. Unknown token equality cannot prove a
-- second enemy; range and engagement must both be positive before a plate adds to the cleave count.
local rogueVictims = {}
for i = 1, 40 do
    local unit = "nameplate" .. i
    rogueVictims[unit] = unit .. "target"
end
local nearby = { at = -1, count = 0, pressure = false, otherPressure = false }
spec:RegisterEvent("NAME_PLATE_UNIT_ADDED", function()
    nearby.at = -1
end)
spec:RegisterEvent("NAME_PLATE_UNIT_REMOVED", function()
    nearby.at = -1
end)
spec:RegisterEvent("PLAYER_TARGET_CHANGED", function()
    nearby.at = -1
end)

local function engagedMelee(unit, victim, probe)
    if
        not probe
        or plain(Facade.UnitExists(unit)) ~= true
        or plain(Facade.UnitCanAttack("player", unit)) ~= true
        or plain(Facade.UnitIsPlayer(unit)) ~= false
        or plain(Facade.UnitIsDeadOrGhost(unit)) ~= false
        or plain(Facade.UnitAffectingCombat(unit)) ~= true
        or plain(Facade.C_Spell.IsSpellInRange(probe, unit)) ~= true
    then
        return false, false
    end
    local onMe = plain(Facade.UnitIsUnit(victim, "player")) == true
    local threat = plain(Facade.UnitThreatSituation("player", unit))
    local onParty = not state.solo
        and (plain(Facade.UnitInParty(victim)) == true or type(plain(Facade.UnitInRaid(victim))) == "number")
    if not onMe and not onParty and type(threat) ~= "number" then
        return false, false
    end
    local pressure = (onMe or type(threat) == "number" and threat >= 2)
        and plain(Facade.UnitCreatureType(unit)) ~= "Elemental"
    -- Cast observations cover the selected target. For other plates, nearby aggro is only a pressure estimate;
    -- the facade's absent cast answer cannot prove they are not casting.
    if unit == "target" then
        pressure = pressure and not Facade.UnitCastingInfo(unit) and not Facade.UnitChannelInfo(unit)
    end
    return true, pressure
end

local function nearbyEnemies()
    if nearby.at == state.now then
        return nearby
    end
    nearby.at, nearby.count, nearby.pressure, nearby.otherPressure = state.now, 0, false, false
    local probe = SINISTER_STRIKE[knownRank(SINISTER_STRIKE)]
    local engaged, pressure = engagedMelee("target", "targettarget", probe)
    if engaged then
        nearby.count = 1
        nearby.pressure = pressure
    end
    -- Existing plates also count after reload or late activation, before any ADDED event is delivered.
    for unit, victim in pairs(rogueVictims) do
        engaged, pressure = engagedMelee(unit, victim, probe)
        if engaged then
            if plain(Facade.UnitIsUnit(unit, "target")) == false then
                nearby.count = nearby.count + 1
                nearby.otherPressure = nearby.otherPressure or pressure
            end
        end
    end
    return nearby
end

spec:RegisterStateExpr("rogue_melee_enemies", function()
    local count = nearbyEnemies().count
    return (state.max_targets == 1 or state.toggle.mode == "single") and min(count, 1) or count
end)

spec:RegisterStateExpr("rogue_pve_target", function()
    local _, instance = Facade.IsInInstance()
    instance = plain(instance)
    return (pveInstance(instance) or instance == "pvp" or instance == "arena")
        and plain(Facade.UnitIsPlayer("target")) == false
        and hostileTarget()
        and not target.is_dummy
end)

spec:RegisterStateExpr("rogue_prepare_stealth", function()
    return readyStealthCue() ~= nil
end)

spec:RegisterStateExpr("rogue_can_poison", function()
    return state.rogue_can_recover
        and plain(Facade.IsMounted()) == false
        and (plain(Facade.UnitExists("target")) == false or state.rogue_pve_target)
end)

spec:RegisterStateExpr("rogue_outdoors", function()
    return plain(Facade.IsInInstance()) == false
end)

spec:RegisterStateExpr("rogue_engaged", function()
    -- Forecast continuation belongs only to this prediction; live engagement is re-read on the next update.
    if buff.rogue_opening_engagement.up then
        return true
    end
    if plain(Facade.UnitAffectingCombat("target")) ~= true then
        return false
    end
    return (target.is_boss and state.encounter)
        or target.is_targeting_player
        or type(plain(Facade.UnitThreatSituation("player", "target"))) == "number"
        or (solo and state.rogue_outdoors and plain(Facade.C_Spell.IsCurrentSpell(6603)) == true)
        or (
            not solo
            and (
                plain(Facade.UnitInParty("targettarget")) == true
                or type(plain(Facade.UnitInRaid("targettarget"))) == "number"
            )
        )
end)

spec:RegisterStateExpr("rogue_melee", function()
    local inRange = plain(Facade.C_Spell.IsSpellInRange(SINISTER_STRIKE[1], "target"))
    if plain(Facade.UnitIsPlayer("target")) == true then
        return inRange == true
    end
    return inRange == true or (inRange == nil and target.within5 and not target.outside5)
end)

-- Damage breaks these effects. Check the selected target's observed auras even when we are already stealthed.
spec:RegisterStateExpr("rogue_attack_allowed", function()
    return not state.rogue_incapacitated and debuff.sap.down and debuff.gouge.down and debuff.blind.down
end)

spec:RegisterStateExpr("rogue_pvp_melee", function()
    local _, instance = Facade.IsInInstance()
    instance = plain(instance)
    return (instance == "none" or instance == "pvp" or instance == "arena")
        and plain(Facade.UnitIsPlayer("target")) == true
        and hostileTarget()
        and state.weapon.size > 0
        and state.rogue_melee
        and state.rogue_attack_allowed
end)

spec:RegisterStateExpr("rogue_pvp_damage", function()
    return state.rogue_pvp_melee
        and (
            buff.rogue_opening_engagement.up
            or combat > 0
                and plain(Facade.UnitAffectingCombat("player")) == true
                and plain(Facade.UnitAffectingCombat("target")) == true
        )
end)

spec:RegisterStateExpr("rogue_pvp_pressure", function()
    return state.rogue_pvp_damage
        and plain(Facade.UnitIsUnit("targettarget", "player")) == true
        and debuff.casting.down
        and debuff.cheap_shot.down
        and debuff.kidney_shot.down
end)

spec:RegisterStateExpr("rogue_field", function()
    local _, instance = Facade.IsInInstance()
    instance = plain(instance)
    return instance ~= "raid"
        and state.rogue_pve_target
        and (instance == "pvp" or instance == "arena" or state.level < 60 or not target.is_boss)
end)

spec:RegisterStateExpr("rogue_sustained", function()
    local _, instance = Facade.IsInInstance()
    instance = plain(instance)
    return pveInstance(instance)
        and plain(Facade.UnitIsPlayer("target")) == false
        and not state.rogue_field
        and hostileTarget()
        and state.rogue_attack_allowed
        and (
            target.is_dummy
            or target.is_boss
            or state.rogue_engaged
            or instance == "raid" and combat > 0 and plain(Facade.UnitAffectingCombat("target")) == true
        )
end)

spec:RegisterStateExpr("rogue_outdoor_opener", function()
    return state.rogue_pve_target and state.rogue_outdoors and not target.is_boss
end)

spec:RegisterStateExpr("rogue_planned_pull", function()
    return state.rogue_sustained and (target.is_boss or target.is_dummy or state.rogue_engaged)
end)

spec:RegisterStateExpr("rogue_durable", function()
    if plain(Facade.UnitIsPlayer("target")) == true then
        return false
    end
    local kind = plain(Facade.UnitClassification("target"))
    return target.is_boss or kind == "elite" or kind == "rareelite" or kind == "worldboss"
end)

spec:RegisterStateExpr("rogue_stunnable", function()
    local kind = plain(Facade.UnitClassification("target"))
    if
        state.weapon.size == 0
        or plain(Facade.UnitIsPlayer("target")) ~= true and (target.is_boss or kind ~= "normal" and kind ~= "rare")
    then
        return false
    end
    local guid = Facade.UnitGUID("target")
    return not Facade.DebuffImmunity("cheap_shot", guid, now)
        and not Facade.DebuffImmunity("kidney_shot", guid, now)
        and not Facade.DebuffRepeatBlocked("cheap_shot", guid, now)
end)

spec:RegisterStateExpr("rogue_behind", function()
    -- An already-stealthed player chooses their own approach. Unknown facing is not a reason to withhold an
    -- opener; a visibly engaged enemy targeting the player is the exception. The explicit override still wins.
    return settings.behind
        or (stealthed.all and not (state.rogue_engaged and plain(Facade.UnitIsUnit("targettarget", "player")) == true))
        or (
            state.rogue_engaged
            and plain(Facade.UnitIsUnit("targettarget", "player")) == false
            and plain(Facade.UnitExists("targettarget")) == true
        )
end)

spec:RegisterStateExpr("rogue_mutilate", function()
    return action.mutilate.known and not action.mutilate.disabled and state.weapon.dagger and state.off_hand.dagger
end)

spec:RegisterStateExpr("rogue_hemorrhage", function()
    return action.hemorrhage.known and not action.hemorrhage.disabled
end)

spec:RegisterStateExpr("rogue_garrote", function()
    return (state.rogue_behind or talent.dirty_deeds.enabled)
        and not Facade.DebuffImmunity("garrote", Facade.UnitGUID("target"), now)
end)

-- The sustained priority manages its own Vanish windows, including after the forecast's initial opening attack.
spec:RegisterStateExpr("rogue_hold_opening_stealth", function()
    return stealthed.all and combat == 0 and buff.rogue_opening_engagement.down and state.rogue_pve_target
end)

spec:RegisterStateExpr("rogue_opening_attack", function()
    return stealthed.all
        and (
            state.rogue_pvp_melee
            or state.rogue_pve_target
                and state.rogue_melee
                and state.weapon.size > 0
                and state.rogue_attack_allowed
                and (state.rogue_field or combat == 0 and buff.rogue_opening_engagement.down)
        )
end)

spec:RegisterStateExpr("rogue_field_damage", function()
    if state.rogue_field then
        return state.rogue_melee
            and state.weapon.size > 0
            and state.rogue_attack_allowed
            and (state.rogue_engaged or state.rogue_outdoors and (combat == 0 or state.false_start > 0))
    end
    return state.rogue_pvp_damage
end)

spec:RegisterStateExpr("rogue_danger", function()
    local enemies = nearbyEnemies()
    return combat > 0
        and (enemies.otherPressure or enemies.pressure and debuff.cheap_shot.down and debuff.kidney_shot.down)
end)

spec:RegisterStateExpr("rogue_high_threat", function()
    local status = plain(Facade.UnitThreatSituation("player", "target"))
    return status == 1 or status == 2 or status == 3
end)

local function shankRefund(talents)
    return (knownRank(SHANK) >= 2 and 25 or 15) + 3 * talents.flash_of_steel.rank
end

spec:RegisterStateExpr("rogue_shank_room", function()
    local refund = shankRefund(talent)
    return energy.hi <= energy.max - (refund - 5) and (not talent.boot_knife.enabled or combo_points.current <= 3)
end)

-- The sustained rotation already dumps three target-bound points with at most six seconds left.
-- On ordinary enemies the observed upper health bound also gives an early-level cue before a lifetime is known.
spec:RegisterStateExpr("rogue_finishing_target", function()
    if target.time_to_die <= 6 then
        return true
    end
    local kind = plain(Facade.UnitClassification("target"))
    if target.is_boss or (kind ~= "normal" and kind ~= "rare" and kind ~= "trivial" and kind ~= "minus") then
        return false
    end
    local upper = Facade.TargetHealthUpperFraction()
    return upper ~= nil and upper > 0 and upper <= 0.2
end)

spec:RegisterStateExpr("rogue_shank_finisher", function()
    if
        combo_points.current ~= 5
        or talent.boot_knife.enabled
        or state.off_hand.size == 0
        or not action.shank.known
        or not state.rogue_shank_room
        or min(energy.lo, energy.actual_lo or energy.lo) < action.shank.cost
    then
        return false
    end
    -- Be conservative about the next finisher: beat even the cheapest learned one. Shank must recover more than
    -- waiting through its own GCD would, and it must be affordable now rather than from a future energy guess.
    local cost = action.eviscerate.known and action.eviscerate.cost or HUGE
    if action.slice_and_dice.known then
        cost = min(cost, action.slice_and_dice.cost)
    end
    if action.rupture.known then
        cost = min(cost, action.rupture.cost)
    end
    if action.death_mark.known then
        cost = min(cost, action.death_mark.cost)
    end
    if cost == HUGE then
        return false
    end
    local wait = energy.timeToLo(cost)
    local recovered = max(0, cost - shankRefund(talent) + action.shank.cost)
    return wait > gcd.execute + 0.1 and energy.timeToLo(recovered) + gcd.execute + 0.1 < wait
end)

spec:RegisterStateExpr("rogue_reserve_kick", function()
    local casting = debuff.casting
    return state.toggle.interrupts
        and action.kick.known
        and casting.up
        and casting.v2 == 0
        and max(cooldown.kick.remains, cooldown.global_cooldown.remains, energy.timeToLo(action.kick.cost)) < casting.remains
        and energy.lo < action.kick.cost
end)

spec:RegisterStateExpr("rogue_start_attack", function()
    return state.rogue_field_damage
        and not stealthed.all
        and buff.rogue_autoattacking.down
        and plain(Facade.C_Spell.IsCurrentSpell(6603)) == false
end)

spec:RegisterSetting("behind", false, {
    type = "toggle",
    name = L["Always Behind"],
    desc = L["Allow attacks that require being behind the target when the addon cannot infer your position."],
    width = "full",
}, "assassination", "combat", "subtlety")

spec:RegisterSetting("pve_continuous_combat", false, {
    type = "toggle",
    name = L["Continuous Combat"],
    desc = L["Keep Slice and Dice on ordinary enemies when you expect to keep fighting between targets. Raid priorities are unchanged."],
    width = "full",
}, "assassination", "combat", "subtlety")

spec:RegisterSetting("stun_spacing", 30, {
    type = "range",
    name = L["Stun Spacing"],
    desc = L["Minimum seconds between our stun attempts on the same target. This conservative spacing is not a full diminishing-returns tracker. Zero disables spacing."],
    min = 0,
    max = 60,
    step = 1,
    width = "full",
}, "assassination", "combat", "subtlety")

spec:RegisterSetting("poison_reminders", true, {
    type = "toggle",
    name = L["Poison Reminders"],
    desc = L["Suggest poisons for uncoated weapons before combat, independently of the Potions toggle. Existing weapon coatings are kept."],
    width = "full",
}, "assassination", "combat", "subtlety")
local poisonChoices = {
    auto = L["Automatic"],
    instant = L["Instant Poison"],
    deadly = L["Deadly Poison"],
    off = L["No Reminder"],
}
spec:RegisterSetting("main_hand_poison", "auto", {
    type = "select",
    name = L["Main Hand Poison"],
    desc = L["Automatic uses Instant Poison. This preference only applies when the weapon is uncoated."],
    values = poisonChoices,
    width = "full",
}, "assassination", "combat", "subtlety")
spec:RegisterSetting("off_hand_poison", "auto", {
    type = "select",
    name = L["Off Hand Poison"],
    desc = L["Automatic prefers Deadly Poison on durable targets and Instant Poison otherwise. This preference only applies when the weapon is uncoated."],
    values = poisonChoices,
    width = "full",
}, "assassination", "combat", "subtlety")

spec:RegisterStateExpr("rogue_poison_main", function()
    if not settings.poison_reminders or settings.main_hand_poison == "off" then
        return 0
    end
    return settings.main_hand_poison == "deadly" and 2 or 1
end)
spec:RegisterStateExpr("rogue_poison_off", function()
    if not settings.poison_reminders or settings.off_hand_poison == "off" then
        return 0
    end
    local durable = settings.off_hand_poison == "auto" and state.rogue_pve_target and state.rogue_durable
    return (settings.off_hand_poison == "deadly" or durable) and 2 or 1
end)

-- The finishers' durations by combo points (DB2 durations and per-point steps): Slice and Dice 6 + 3 a point,
-- Improved Slice and Dice +15% a rank (14165 aura 108 base 15); Rupture 6 + 2 a point. Blood Splatter (1329256: duration
-- +6000 ms on Rupture's class mask, +9000 ms on Garrote's) adds 6 s to Rupture and 9 s to Garrote. Read at the
-- cast, so `now` and `handler` pass them (the auras' registered durations are the 5-point ones).
local function sndDuration(cp, rank)
    return (6 + 3 * cp) * (1 + 0.15 * rank)
end

-- Combo points: a count the game binds to the target (only the current target's is usable), not a pool.
spec:RegisterResource(Enum.PowerType.ComboPoints, nil, nil, { onTarget = true, points = true })
-- Adrenaline Rush (13750 aura 110 misc 3 base 100): +100% energy regen while it is up, a rate multiplier (C3b).
-- regen: energy's base rate a second, the belief's from the build until a plain rate read (energy is secret even out
-- of combat): wowsims/forever's 1 energy every 0.1 s (sim/core/energy.go:48-49).
-- refundOnAvoid: the share of the energy an ability flagged `refundOnAvoid = true` gives back when dodged, parried or
-- missed (wowsims/forever's MissRefund, spelldata/attributes.go: 0.8 where the DB2 flags Discount Power On Miss and the
-- spell issues the refund). Not Slice and Dice, Vanish or the poisons; Gouge is flagged in the DB2 but wowsims issues
-- no refund for it, so its registration below leaves `refundOnAvoid` off.
spec:RegisterResource(Enum.PowerType.Energy, {
    adrenaline_rush = { aura = "adrenaline_rush", mult = 2 },
}, nil, { regen = 10, rest = "max", refundOnAvoid = 0.8 }) -- rest: energy rests full out of combat

-- Talents: { talent tree (1 Assassination, 2 Combat, 3 Subtlety: the dominant tree picks the spec), rank 1's spell,
-- max rank }: Forever's tree as wowsims/forever's ui/sim/talents/trees/rogue.json lists it (tools/wowsims/talents.lua
-- writes it; tests/Forever/talent_trees_spec.lua checks it and the spec detection over it). A key is Classic's where the
-- talent exists there (code reads `talent.<key>.rank`; Setup is setup_talent), else the snake_case of the node's name.
spec:RegisterTalents({
    -- Assassination (tree 1)
    improved_gouge = { 1, 13741, 3 },
    remorseless_attacks = { 1, 14144, 2 },
    malice = { 1, 14138, 5 },
    ruthlessness = { 1, 14156, 3 },
    improved_expose_armor = { 1, 14168, 2 },
    improved_slice_and_dice = { 1, 14165, 3 },
    vigor = { 1, 14983, 2 },
    blood_splatter = { 1, 1329256, 1 },
    lethality = { 1, 14128, 2 },
    vile_poisons = { 1, 16513, 5 },
    cold_blood = { 1, 14177, 1 },
    improved_poisons = { 1, 14113, 5 },
    relentless_strikes = { 1, 14179, 5 },
    venom = { 1, 1329328, 1 }, -- Shank's 6 s poison bonus
    improved_kidney_shot = { 1, 14174, 2 },
    seal_fate = { 1, 14186, 3 },
    mutilate = { 1, 399956, 1 },
    -- Combat (tree 2)
    coup_de_grace = { 2, 14162, 3 },
    efficient_strikes = { 2, 13732, 2 },
    lightning_reflexes = { 2, 13712, 5 },
    puncturing_wounds = { 2, 1224716, 3 },
    deflection = { 2, 13713, 3 },
    precision = { 2, 13705, 3 },
    improved_sprint = { 2, 13743, 2 },
    endurance = { 2, 13742, 2 },
    riposte = { 2, 14251, 1 },
    composure = { 2, 1329265, 2 },
    improved_kick = { 2, 13754, 2 },
    flawless_execution = { 2, 1310711, 1 },
    weapon_expertise = { 2, 30919, 2 },
    aggression = { 2, 18427, 3 },
    dual_wield_specialization = { 2, 13715, 2 },
    blade_flurry = { 2, 13877, 1 },
    hack_and_slash_3 = { 2, 13960, 5 },
    flash_of_steel = { 2, 1329284, 5 }, -- Shank: +3 energy and -0.4 s cooldown a rank
    adrenaline_rush = { 2, 13750, 1 },
    -- Subtlety (tree 3)
    setup_talent = { 3, 13983, 3 },
    master_of_deception = { 3, 13958, 3 },
    opportunity = { 3, 14057, 5 },
    dirty_deeds = { 3, 14082, 2 },
    camouflage = { 3, 13975, 3 },
    improved_ambush = { 3, 14079, 3 },
    dirty_tricks = { 3, 1224782, 2 },
    initiative = { 3, 13976, 3 },
    premeditation = { 3, 14183, 1 },
    serrated_blades = { 3, 14171, 3 },
    elusiveness = { 3, 13981, 2 },
    ghostly_strike = { 3, 14278, 1 },
    quick_getaway = { 3, 1310728, 2 },
    heightened_senses = { 3, 30894, 2 },
    preparation = { 3, 14185, 1 },
    hemorrhage = { 3, 16511, 1 },
    boot_knife = { 3, 1329286, 5 }, -- Shank's chance of 2 combo points (20% a rank): the certain 5/5 part only
    death_mark = { 3, 1316709, 1 },
})

spec:RegisterAuras({
    -- The poisons (id-less): up while either weapon carries one of the ranks' enchant IDs (DB2 70707, Effect 360's misc
    -- value, lowest rank first), read from the client; 30 minutes (the effect's 1800 s; in-game check L37).
    instant_poison = { enchants = { 323, 324, 325, 623, 624, 625 }, duration = 1800, max_stack = 1 },
    deadly_poison = { enchants = { 7, 8, 626, 627, 2630 }, duration = 1800, max_stack = 1 },
    crippling_poison = { enchants = { 22, 603 }, duration = 1800, max_stack = 1 },
    mind_numbing_poison = { enchants = { 35, 23, 643 }, duration = 1800, max_stack = 1 },
    wound_poison = { enchants = { 703, 704, 705, 706 }, duration = 1800, max_stack = 1 },
    adrenaline_rush = {
        id = 13750,
        duration = 15,
        max_stack = 1,
    },
    -- Remorseless (14143, the talent 14144's buff: 20 s, one charge, +40% crit on the strikes the pin's mask names): a
    -- kill opens it and no event here ties a death to our kill, so only a client or Cooldown Manager read shows it.
    remorseless = {
        id = 14143,
        copy = { 14144 }, -- the Cooldown Manager's entry links the talent's id
        duration = 20,
        max_stack = 1,
    },
    -- Slice and Dice (5171) and Blade Flurry (13877) each give +20% melee haste (A_MOD_MELEE_HASTE_3, pin spell rows):
    -- unmodelled: the core's aura field `swingHaste` (C5) would rescale the swing clock, not set here yet (attack speed
    -- is secret in combat).
    blade_flurry = {
        id = 13877,
        duration = 15,
        max_stack = 1,
    },
    -- One charge: the next Sinister Strike, Backstab, Ambush, Eviscerate or Mutilate crits (its cast takes it).
    cold_blood = {
        id = 14177,
        duration = 3600,
        max_stack = 1,
    },
    cheap_shot = {
        id = 1833,
        duration = 4,
        max_stack = 1,
        debuffRepeatGroup = "controlled_stun",
        debuffRepeatDelay = 30,
        debuffRepeatSetting = "stun_spacing",
        debuffRetryDelay = 30,
    },
    kidney_shot = {
        id = 1324474,
        copy = { 1324475, 408, 8643 },
        duration = 6,
        max_stack = 1,
        debuffRepeatGroup = "controlled_stun",
        debuffRepeatDelay = 30,
        debuffRepeatSetting = "stun_spacing",
        debuffRetryDelay = 30,
    },
    rogue_autoattacking = { duration = 3600, max_stack = 1 },
    rogue_opening_engagement = { duration = 3600, max_stack = 1 },
    -- Death Mark (rank 4 1325758, 6 s): the mark's payout lands when it ends.
    death_mark = {
        id = 1325758,
        copy = { 1316709, 1325756, 1325757 },
        duration = 6,
        max_stack = 1,
    },
    expose_armor = {
        id = 8647,
        copy = rest(EXPOSE_ARMOR),
        duration = 30,
        max_stack = 1,
    },
    garrote = {
        id = 703,
        debuffMechanic = "bleed",
        debuffImmuneNPCs = { 114 }, -- Harvest Watcher, verified in Forever.
        copy = rest(GARROTE),
        duration = 18,
        tick_time = 3,
        max_stack = 1,
    },
    ghostly_strike = {
        id = 14278,
        duration = 7,
        max_stack = 1,
    },
    -- The next Ambush or Garrote needs no Stealth (1329326, 7 s, one charge): Ghostly Strike's landing gives it, either
    -- cast takes it (wowsims talents_subtlety.go). From our cast's `now`, as the strike's own buff.
    ghostly_strike_next = {
        id = 1329326,
        duration = 7,
        max_stack = 1,
    },
    hemorrhage = {
        id = 16511,
        duration = 15,
        max_stack = 1,
    },
    rupture = {
        id = 1943,
        debuffMechanic = "bleed",
        debuffImmuneNPCs = { 114 }, -- Harvest Watcher, verified in Forever.
        copy = rest(RUPTURE),
        duration = 16,
        tick_time = 2,
        max_stack = 1,
    },
    slice_and_dice = {
        id = 5171,
        copy = { 6774 },
        duration = 21,
        max_stack = 1,
    },
    -- Until cancelled (DB2 -1); the IsStealthed read puts it up or down (Sources/Forms.lua, C5).
    stealth = {
        id = 1784,
        copy = rest(STEALTH),
        duration = 3600,
        max_stack = 1,
        isStealthed = true,
    },
    vanish = {
        id = 11327,
        copy = { 11329, 1856, 1857 }, -- the Cooldown Manager's Vanish entries link the spell ids 1856 and 1857
        duration = 10,
        max_stack = 1,
        isStealthed = true,
    },
    -- Poised (passive 1328825, buff 1328826; wowsims poised.go): out of combat at full energy the next Ambush, Backstab,
    -- Blade Flurry, Eviscerate, Expose Armor, Garrote, Ghostly Strike, Hemorrhage, Kick, Mutilate, Riposte, Rupture,
    -- Sinister Strike or Slice and Dice costs 10 less (the cost modifier below; Composure adds to it in `spend`). One
    -- charge. Read from the client out of combat (the player aura walk), carried by the belief in combat. Not yet
    -- checked in game (the Druid's Poised is the same shape).
    poised = {
        id = 1328826,
        duration = 3600,
        max_stack = 1,
    },
    -- Sprint (2983, ranks 8696 and 11305; the buff is the spell) and Evasion (5277): 15 s, off the GCD.
    sprint = {
        id = 2983,
        copy = { 8696, 11305 },
        duration = 15,
        max_stack = 1,
    },
    evasion = {
        id = 5277,
        duration = 15,
        max_stack = 1,
    },
    -- Auras the Cooldown Manager's buff entries link (cdm fixture, the owner's export): the abilities' own ids and
    -- Forever's debuff ids, every rank. Effects on the target or no stated effect: durations are the DB2's, nothing reads them.
    distract = { id = 1725, duration = 10, max_stack = 1 },
    feint = { id = 1966, copy = { 6768, 8637, 11303, 25302 }, duration = 1, max_stack = 1 },
    blind = { id = 1324477, copy = { 2094 }, duration = 10, max_stack = 1 },
    gouge = { id = 1324481, copy = { 1776, 1777, 8629, 11285, 11286 }, duration = 4, max_stack = 1 },
    sap = { id = 1324482, copy = { 1324483, 1324484 }, duration = 45, max_stack = 1 },
    silenced_kick = { id = 1324485, duration = 3, max_stack = 1 },
    -- Venom (talent 1329328): Shank gives +30% poison damage for 6 s.
    venom = {
        id = 1310703,
        duration = 6,
        max_stack = 1,
    },
})

-- Poised's discount: aura 107 misc 14 -10 flat Energy on the class mask {255727518, 2099456, 67108864} against
-- SpellClassSet 8, read off the pin's class flags (the kit's rank-1 IDs, the ranks through each ability's `copy`;
-- Shank, Death Mark, Vanish and Premeditation are not in it); one charge.
spec:RegisterCostMod({
    aura = "poised",
    flat = -10,
    charges = 1,
    -- ... and Feint, Gouge, Kidney Shot, Cheap Shot, Sap, Blind and Distract (mask bits 27, 3, 21, 10, 7, 24, 12)
    spells = {
        8676,
        53,
        13877,
        2098,
        8647,
        703,
        14278,
        16511,
        1766,
        1310707,
        14251,
        1943,
        1752,
        5171,
        1966,
        1776,
        408,
        1833,
        6770,
        2094,
        1725,
    },
})

-- Stealth by kind (Hekili's Classic table, Forever's two auras): the APLs and Hekili's keybinding order read `.all`.
spec:RegisterStateTable(
    "stealthed",
    setmetatable({}, {
        __index = function(_, k)
            if k == "all" or k == "rogue" then
                return buff.stealth.up or buff.vanish.up
            elseif k == "remains" or k == "all_remains" or k == "rogue_remains" then
                return max(buff.stealth.remains, buff.vanish.remains)
            end
            return false
        end,
    })
)

-- An ability that starts combat breaks Stealth and Vanish in the sim (Hekili's Classic hook); Stealth's 10 s cooldown
-- starts then. Our casts' `now` write the same in the belief.
spec:RegisterHook("runHandler", function(key)
    local a = class.abilities[key]
    if (not a or a.startsCombat) and (buff.stealth.up or buff.vanish.up) then
        if a and a.startsCombat and state.rogue_opening_attack then
            applyBuff("rogue_opening_engagement")
        end
        if buff.stealth.up then
            setCooldown("stealth", 10 - 2 * talent.camouflage.rank)
        end
        removeBuff("stealth")
        removeBuff("vanish")
    end
end)

-- Riposte's window (L138; the Forever client answers Riposte as usable only inside the 5 s a parry opens): the client's
-- usability flip is the evaluator, its false->true edge opens the window, the flip back (Riposte cast, or the 5 s)
-- closes it. The belief owns the span, so it forecasts and survives a rebuild. (Runs in the belief's `now` context.)
local function riposteUsable()
    local r = knownRank(RIPOSTE)
    if r == 0 then
        return false
    end
    local usable, noMana = IsSpellUsable(RIPOSTE[r])
    return usable == true or noMana == true
end
spec:RegisterWindow("riposte", {
    evaluator = riposteUsable,
    duration = 5,
    close_on_false = true,
})

-- A finisher needs a combo point (its `usable`; with `ladder = false` its short answers are no energy rungs, C9).
local function finisherUsable()
    return combo_points.current > 0, "requires combo points"
end

-- A poison reminder (C4): the best of `items` in the bags, offered while one is there; its use (a 3 s cast, DB2) puts
-- its own aura `key` and the slot's pseudo-aura up for 30 minutes in the sim. The belief reads enchants from the
-- client. The priority only offers these before combat with Poison Reminders enabled and labels the hand.
local function poison(name, items, kind, key)
    local function best(playerLevel)
        for i = 1, #items do
            local item = items[i]
            if (playerLevel or 0) >= POISON_LEVEL[item] and GetItemCount(item) > 0 then
                return item, true
            end
        end
        return items[#items], false
    end
    return {
        name = name,
        cast = 3,
        cooldown = 0,
        gcd = "off",

        item = function()
            return best(level)
        end,
        items = items,
        bagItem = true,

        startsCombat = false,
        usable = function()
            local _, have = best(level)
            return settings.poison_reminders and have, "requires enabled poison reminders and usable poison in the bags"
        end,

        handler = function()
            applyBuff(key, 1800)
            local mainKind = settings.main_hand_poison == "off" and 0
                or settings.main_hand_poison == "deadly" and 2
                or 1
            local slot = state.main_hand.size > 0
                    and mainKind == kind
                    and not buff.main_hand_enchant.up
                    and "main_hand_enchant"
                or "off_hand_enchant"
            applyBuff(slot, 1800)
        end,
    }
end

-- Preparation's reset set (owner, ledger L854: Forever's Preparation finishes the cooldown of every other Rogue
-- ability, as the Classic tooltip says; wowsims's list is narrower): every Rogue ability this file registers with a
-- cooldown, from the two Rogue tables below (not the poisons, racials or items, registered elsewhere). Load time only.
local PREPARATION_RESETS = {}
local function rogue(abilities)
    for key, a in pairs(abilities) do
        if key ~= "preparation" and a.cooldown ~= 0 then
            PREPARATION_RESETS[#PREPARATION_RESETS + 1] = key
        end
    end
    table.sort(PREPARATION_RESETS)
    return abilities
end

spec:RegisterAbilities(rogue({
    auto_attack = {
        id = 6603,
        texture = 135274, -- INV_Sword_04: the same Attack artwork with every equipped weapon.
        cooldown = 0,
        gcd = "off",
        startsCombat = true,
        known = knows({ 6603 }),
        usable = function()
            return state.rogue_start_attack, "requires an eligible melee target with autoattack off and Stealth down"
        end,
        handler = function()
            applyBuff("rogue_autoattacking")
        end,
    },

    adrenaline_rush = {
        id = 13750,
        cast = 0,
        cooldown = 300,
        gcd = "totem",

        startsCombat = false,
        known = knows(ADRENALINE_RUSH),
        toggle = "cooldowns",

        now = function()
            applyBuff("adrenaline_rush")
        end,

        handler = function()
            applyBuff("adrenaline_rush")
        end,
    },

    ambush = {
        id = 8676,
        copy = rest(AMBUSH),
        cast = 0,
        cooldown = 0,
        gcd = "totem",

        spend = function()
            return poised(buff, talent, 60)
        end,
        spendType = "energy",

        startsCombat = true,
        refundOnAvoid = true, -- wowsims ambush.go; DB2 Discount Power On Miss
        known = knows(AMBUSH),

        -- In Stealth or Vanish, or after a Ghostly Strike; a dagger and being behind are the player's (settings).
        usable = function()
            return buff.stealth.up or buff.vanish.up or buff.ghostly_strike_next.up, "requires stealth"
        end,

        now = function()
            removeBuff("stealth")
            removeBuff("vanish")
            removeBuff("ghostly_strike_next")
            removeBuff("cold_blood")
            gain(1, "combo_points")
        end,

        handler = function()
            removeBuff("ghostly_strike_next")
            removeBuff("cold_blood")
            gain(talent.initiative.rank >= 3 and 2 or 1, "combo_points")
        end,
    },

    backstab = {
        id = 53,
        copy = rest(BACKSTAB),
        cast = 0,
        cooldown = 0,
        gcd = "totem",

        spend = function()
            return poised(buff, talent, 60)
        end,
        spendType = "energy",

        startsCombat = true,
        refundOnAvoid = true, -- wowsims backstab.go; DB2 Discount Power On Miss
        known = knows(BACKSTAB),

        now = function()
            removeBuff("cold_blood")
            gain(1, "combo_points")
        end,

        handler = function()
            removeBuff("cold_blood")
            gain(1, "combo_points")
        end,
    },

    blade_flurry = {
        id = 13877,
        cast = 0,
        cooldown = 120,
        gcd = "totem",

        spend = function()
            return poised(buff, talent, 25)
        end,
        spendType = "energy",

        startsCombat = false,
        known = knows(BLADE_FLURRY),
        toggle = "cooldowns",

        now = function()
            applyBuff("blade_flurry")
        end,

        handler = function()
            applyBuff("blade_flurry")
        end,
    },

    cold_blood = {
        id = 14177,
        cast = 0,
        cooldown = 180,
        gcd = "off",

        startsCombat = false,
        known = knows(COLD_BLOOD),
        toggle = "cooldowns",

        now = function()
            applyBuff("cold_blood")
        end,

        handler = function()
            applyBuff("cold_blood")
        end,
    },

    eviscerate = {
        id = 2098,
        copy = rest(EVISCERATE),
        cast = 0,
        cooldown = 0,
        gcd = "totem",

        spend = function()
            return poised(buff, talent, max(0, 35 - 15 * talent.flawless_execution.rank)) -- 1310711's -15 (4b0030a44b; the log's 20)
        end,
        spendType = "energy",

        startsCombat = true,
        refundOnAvoid = true, -- wowsims eviscerate.go; DB2 Discount Power On Miss
        known = knows(EVISCERATE),
        ladder = false, -- a finisher: an answer short of energy may be short of combo points (C9)
        usable = finisherUsable,

        now = function()
            removeBuff("cold_blood")
            relentless(talent, combo_points.current, gain, mayGain)
        end,

        handler = function()
            removeBuff("cold_blood")
            relentless(talent, combo_points.current, gain)
            spend(combo_points.current, "combo_points")
        end,
    },

    expose_armor = {
        id = 8647,
        expects = "debuff", -- no damage (DB2, wowsims): its ticket takes its own avoid only
        copy = rest(EXPOSE_ARMOR),
        cast = 0,
        cooldown = 0,
        gcd = "totem",

        spend = function()
            return poised(buff, talent, max(0, 25 - IMPROVED_EXPOSE_ARMOR[talent.improved_expose_armor.rank])) -- the curve {-5, -10}
        end,
        spendType = "energy",

        startsCombat = true,
        refundOnAvoid = true, -- wowsims expose_armor.go; DB2 Discount Power On Miss
        known = knows(EXPOSE_ARMOR),
        ladder = false,
        usable = finisherUsable,

        now = function()
            applyDebuff("target", "expose_armor")
            relentless(talent, combo_points.current, gain, mayGain)
        end,

        handler = function()
            applyDebuff("target", "expose_armor")
            relentless(talent, combo_points.current, gain)
            spend(combo_points.current, "combo_points")
        end,
    },

    garrote = {
        id = 703,
        debuffApplication = "garrote",
        copy = rest(GARROTE),
        cast = 0,
        cooldown = 0,
        gcd = "totem",

        spend = function() -- Dirty Deeds (14082: aura 107 misc 14 -20, the talent's whole)
            return poised(buff, talent, max(0, 50 - 10 * talent.dirty_deeds.rank))
        end,
        spendType = "energy",

        startsCombat = true,
        refundOnAvoid = true, -- wowsims garrote.go; DB2 Discount Power On Miss
        known = knows(GARROTE),
        missable = true,

        usable = function()
            return buff.stealth.up or buff.vanish.up or buff.ghostly_strike_next.up, "requires stealth"
        end,

        now = function()
            removeBuff("stealth")
            removeBuff("vanish")
            removeBuff("ghostly_strike_next")
            applyDebuff("target", "garrote", 18 + 9 * talent.blood_splatter.rank)
            gain(1, "combo_points")
        end,

        handler = function()
            removeBuff("ghostly_strike_next")
            applyDebuff("target", "garrote", 18 + 9 * talent.blood_splatter.rank)
            gain(talent.initiative.rank >= 3 and 2 or 1, "combo_points")
        end,
    },

    ghostly_strike = {
        id = 14278,
        cast = 0,
        cooldown = 20,
        gcd = "totem",

        spend = function()
            return poised(buff, talent, 40)
        end,
        spendType = "energy",

        startsCombat = true,
        refundOnAvoid = true, -- wowsims talents_subtlety.go; DB2 Discount Power On Miss
        known = knows(GHOSTLY_STRIKE),

        now = function()
            applyBuff("ghostly_strike")
            applyBuff("ghostly_strike_next")
            gain(1, "combo_points")
        end,
        onAvoid = function() -- the next-Garrote buff is the landing's: a dodge, parry or miss gives none
            removeBuff("ghostly_strike_next")
        end,

        handler = function()
            applyBuff("ghostly_strike")
            applyBuff("ghostly_strike_next")
            gain(1, "combo_points")
        end,
    },

    hemorrhage = {
        id = 16511,
        cast = 0,
        cooldown = 0,
        gcd = "totem",

        spend = function()
            return poised(buff, talent, max(0, 35 - EFFICIENT_STRIKES[talent.efficient_strikes.rank])) -- the log's 30 at rank 2
        end,
        spendType = "energy",

        startsCombat = true,
        refundOnAvoid = true, -- wowsims talents_subtlety.go; DB2 Discount Power On Miss
        known = knows(HEMORRHAGE),
        missable = true,

        now = function()
            applyDebuff("target", "hemorrhage")
            gain(1, "combo_points")
        end,

        handler = function()
            applyDebuff("target", "hemorrhage")
            gain(1, "combo_points")
        end,
    },

    kick = {
        id = 1766,
        copy = rest(KICK),
        cast = 0,
        cooldown = 10,
        gcd = "totem",

        spend = function()
            return poised(buff, talent, 25)
        end,
        spendType = "energy",

        startsCombat = true,
        refundOnAvoid = true, -- wowsims kick.go; DB2 Discount Power On Miss
        known = knows(KICK),
        toggle = "interrupts",
        debuff = "casting",
        priorityInterruptRange = { 0, 5 },
        readyTime = function()
            if state.rogue_field and debuff.casting.up and debuff.casting.v2 == 0 then
                return cooldown.global_cooldown.remains
            end
            return max(cooldown.global_cooldown.remains, state.timeToInterrupt())
        end,

        handler = function()
            interrupt()
        end,
    },

    -- Combat talent (DB2 14251: 10 energy, 6 s cooldown, off the global cooldown, 5 yd, a strike that also disarms for
    -- 6 s). Usable only in the 5 s window after a parry (window.riposte, from the client's usability answer). On the
    -- Combat priority, in the window (owner R70).
    riposte = {
        id = 14251,
        cast = 0,
        cooldown = 6,
        gcd = "off",

        spend = function()
            return poised(buff, talent, 10)
        end,
        spendType = "energy",

        startsCombat = true,
        known = knows(RIPOSTE),
        usable = function()
            return window.riposte.up, "needs a parry in the last 5 s"
        end,

        now = function()
            closeWindow("riposte")
        end,

        handler = function()
            closeWindow("riposte")
        end,
    },

    -- Both hands; +2 combo points (one effect).
    mutilate = {
        id = 1310707,
        copy = rest(MUTILATE),
        cast = 0,
        cooldown = 0,
        gcd = "totem",

        spend = function()
            return poised(buff, talent, 60)
        end,
        spendType = "energy",

        startsCombat = true,
        refundOnAvoid = true, -- wowsims talents_assassination.go; DB2 Discount Power On Miss
        known = knows(MUTILATE),

        now = function()
            removeBuff("cold_blood")
            gain(2, "combo_points")
        end,

        handler = function()
            removeBuff("cold_blood")
            gain(2, "combo_points")
        end,
    },

    -- +2 combo points (14183 effect 30 base 2); its 20 s hold of them is unmodelled. Whether it needs Stealth on
    -- Forever is checkpoint Q14 (wowsims casts it in and out of stealth).
    premeditation = {
        id = 14183,
        cast = 0,
        cooldown = 120,
        gcd = "off",

        startsCombat = false,
        known = knows(PREMEDITATION),
        toggle = "cooldowns",

        handler = function()
            gain(2, "combo_points")
        end,
    },

    -- Finishes the cooldowns of every other Rogue ability (PREPARATION_RESETS, above; owner, ledger L854). `resets`
    -- names the set for the harness world.
    preparation = {
        id = 14185,
        cast = 0,
        cooldown = 600,
        gcd = "totem",

        startsCombat = false,
        known = knows(PREPARATION),
        toggle = "cooldowns",
        resets = PREPARATION_RESETS,

        now = function()
            for i = 1, #PREPARATION_RESETS do
                setCooldown(PREPARATION_RESETS[i], 0)
            end
        end,

        handler = function()
            for i = 1, #PREPARATION_RESETS do
                setCooldown(PREPARATION_RESETS[i], 0)
            end
        end,
    },

    rupture = {
        id = 1943,
        debuffApplication = "rupture",
        copy = rest(RUPTURE),
        cast = 0,
        cooldown = 0,
        gcd = "totem",

        spend = function()
            return poised(buff, talent, 25)
        end,
        spendType = "energy",

        startsCombat = true,
        refundOnAvoid = true, -- wowsims rupture.go; DB2 Discount Power On Miss
        known = knows(RUPTURE),
        missable = true,
        ladder = false,
        usable = finisherUsable,

        now = function()
            applyDebuff("target", "rupture", 6 + 2 * combo_points.current + 6 * talent.blood_splatter.rank)
            relentless(talent, combo_points.current, gain, mayGain)
        end,

        handler = function()
            applyDebuff("target", "rupture", 6 + 2 * combo_points.current + 6 * talent.blood_splatter.rank)
            relentless(talent, combo_points.current, gain)
            spend(combo_points.current, "combo_points")
        end,
    },

    sinister_strike = {
        id = 1752,
        copy = rest(SINISTER_STRIKE),
        cast = 0,
        cooldown = 0,
        gcd = "totem",

        spend = function()
            return poised(buff, talent, max(0, 45 - EFFICIENT_STRIKES[talent.efficient_strikes.rank]))
        end,
        spendType = "energy",

        startsCombat = true,
        refundOnAvoid = true, -- wowsims sinister_strike.go; DB2 Discount Power On Miss
        known = knows(SINISTER_STRIKE),

        now = function()
            removeBuff("cold_blood")
            gain(1, "combo_points")
        end,

        handler = function()
            removeBuff("cold_blood")
            gain(1, "combo_points")
        end,
    },

    slice_and_dice = {
        id = 5171,
        copy = { 6774 },
        cast = 0,
        cooldown = 0,
        gcd = "totem",

        spend = function()
            return poised(buff, talent, 25)
        end,
        spendType = "energy",

        startsCombat = false,
        known = knows(SLICE_AND_DICE),
        ladder = false,
        usable = finisherUsable,

        -- Replaces the running one (checkpoint Q8).
        now = function()
            applyBuff("slice_and_dice", sndDuration(combo_points.current, talent.improved_slice_and_dice.rank))
            relentless(talent, combo_points.current, gain, mayGain)
        end,

        handler = function()
            applyBuff("slice_and_dice", sndDuration(combo_points.current, talent.improved_slice_and_dice.rank))
            relentless(talent, combo_points.current, gain)
            spend(combo_points.current, "combo_points")
        end,
    },

    stealth = {
        id = 1784,
        copy = rest(STEALTH),
        cast = 0,
        cooldown = function()
            return 10 - 2 * talent.camouflage.rank -- Camouflage 13975's second effect: -2 / -4 / -6 s on Stealth's mask
        end,
        gcd = "off",

        startsCombat = false,
        known = knows(STEALTH),
        nobuff = "stealth",

        usable = function()
            return combat == 0, "cannot be in combat"
        end,

        now = function()
            applyBuff("stealth")
        end,

        handler = function()
            applyBuff("stealth")
        end,
    },

    vanish = {
        id = 1856,
        copy = rest(VANISH),
        cast = 0,
        cooldown = function()
            return 300 - 45 * talent.elusiveness.rank -- Elusiveness 13981: -45 / -90 s, on Vanish and Blind
        end,
        gcd = "off",

        startsCombat = false,
        known = knows(VANISH),
        toggle = "cooldowns",

        now = function()
            applyBuff("vanish")
        end,

        handler = function()
            applyBuff("vanish")
        end,
    },

    -- Forever-only (levels 24 and 44, 5 energy, 10 s): an off-hand strike that gives 15 (rank 1) or 25 (rank 2) energy
    -- and 3 more a Flash of Steel rank, which also shortens its cooldown 0.4 s a rank; with Venom it gives the poison
    -- bonus. No combo point of its own (wowsims's Shank is no builder); Boot Knife at 5/5 gives 2 for certain (the log:
    -- 17 of 17 Shanks), ranks 1-4 are a chance that is not modelled.
    shank = {
        id = 1329283,
        copy = { 1329549 },
        cast = 0,
        cooldown = function()
            return 10 - 0.4 * talent.flash_of_steel.rank
        end,
        gcd = "totem",

        spend = 5,
        spendType = "energy",

        startsCombat = true,
        known = knows(SHANK),

        now = function()
            gain((knownRank(SHANK) >= 2 and 25 or 15) + 3 * talent.flash_of_steel.rank, "energy")
            if talent.venom.enabled then
                applyBuff("venom")
            end
            if talent.boot_knife.rank >= 5 then
                gain(2, "combo_points")
            end
        end,

        handler = function()
            gain((knownRank(SHANK) >= 2 and 25 or 15) + 3 * talent.flash_of_steel.rank, "energy")
            if talent.venom.enabled then
                applyBuff("venom")
            end
            if talent.boot_knife.rank >= 5 then
                gain(2, "combo_points")
            end
        end,
    },

    -- Subtlety's finisher (talent, levels 40/48/56/60: 25 energy, 1 combo point at least, 10 s): a 6 s mark that deals a
    -- share of what the rogue deals the target when it ends (the payout is not modelled).
    death_mark = {
        id = 1316709,
        copy = rest(DEATH_MARK),
        cast = 0,
        debuffApplication = "death_mark",
        cooldown = 10,
        gcd = "totem",

        spend = 25,
        spendType = "energy",

        startsCombat = true,
        refundOnAvoid = true, -- wowsims death_mark.go IssueRefund on a miss
        known = knows(DEATH_MARK),
        missable = true,
        ladder = false,
        usable = finisherUsable,

        now = function()
            applyDebuff("target", "death_mark")
            relentless(talent, combo_points.current, gain, mayGain)
        end,

        handler = function()
            applyDebuff("target", "death_mark")
            relentless(talent, combo_points.current, gain)
            spend(combo_points.current, "combo_points")
        end,
    },
}))

-- Utility abilities. Costs, cooldowns and GCDs come from the pin's spells_auto_gen.go.
local GOUGE = { 1776, 1777, 8629, 11285, 11286 }
local SAP = { 6770, 2070, 11297 }
local BLIND = { 2094 }
local SPRINT = { 2983, 8696, 11305 }
local DISTRACT = { 1725 }
local REDIRECT = { 438040 } -- unverified on Forever: `known` hides it where the spellbook has no such spell

spec:RegisterAbilities(rogue({
    -- 20 energy, 10 s; wowsims refunds a dodged or parried one (feint.go).
    feint = {
        id = 1966,
        copy = rest(FEINT),
        cast = 0,
        cooldown = 10,
        gcd = "totem",

        spend = function()
            return poised(buff, talent, 20)
        end,
        spendType = "energy",

        startsCombat = true,
        refundOnAvoid = true,
        known = knows(FEINT),
        toggle = "defensives",
        readyTime = function()
            return cooldown.global_cooldown.remains
        end,

        now = function()
            removeBuff("stealth")
            removeBuff("vanish")
        end,
    },

    -- 45 energy, 10 s, +1 combo point (the pin's Energize effect).
    gouge = {
        id = 1776,
        copy = rest(GOUGE),
        cast = 0,
        cooldown = 10,
        gcd = "totem",

        spend = function()
            return poised(buff, talent, 45)
        end,
        spendType = "energy",

        startsCombat = true,
        known = knows(GOUGE),

        -- (L1832 review M7) its point is the handler's only: no `now` gain, so no point fact (the rows decide its
        -- avoid; it refunds nothing); wowsims has no cast for it, so no parity gap
        now = function()
            removeBuff("stealth")
            removeBuff("vanish")
        end,

        handler = function()
            gain(1, "combo_points")
        end,
    },

    -- A finisher: 25 energy and every combo point, 20 s; in Relentless Strikes's mask.
    kidney_shot = {
        id = 408,
        copy = rest(KIDNEY_SHOT),
        cast = 0,
        cooldown = 20,
        gcd = "totem",

        spend = function()
            return poised(buff, talent, 25)
        end,
        spendType = "energy",

        startsCombat = true,
        known = knows(KIDNEY_SHOT),
        ladder = false,
        refundOnAvoid = true,
        expects = "debuff",
        toggle = "interrupts",
        priorityInterruptRange = { 0, 5 },
        priorityInterruptStun = true,
        priorityInterruptTargetOnly = true, -- combo points and stun eligibility are only checked on the selected enemy
        readyTime = function()
            return cooldown.global_cooldown.remains
        end,
        usable = finisherUsable,

        now = function()
            removeBuff("stealth")
            removeBuff("vanish")
            applyDebuff("target", "kidney_shot", combo_points.current + knownRank(KIDNEY_SHOT) - 1)
            relentless(talent, combo_points.current, gain, mayGain)
        end,

        handler = function()
            applyDebuff("target", "kidney_shot", combo_points.current + knownRank(KIDNEY_SHOT) - 1)
            relentless(talent, combo_points.current, gain)
            spend(combo_points.current, "combo_points")
            interrupt()
        end,
    },

    -- The Stealth opener: 60 energy (Dirty Deeds -10 a rank), +2 combo points.
    cheap_shot = {
        id = 1833,
        cast = 0,
        cooldown = 0,
        gcd = "totem",

        spend = function()
            return poised(buff, talent, max(0, 60 - 10 * talent.dirty_deeds.rank))
        end,
        spendType = "energy",

        startsCombat = true,
        known = knows(CHEAP_SHOT),
        ladder = false,
        refundOnAvoid = true,
        expects = "debuff",

        usable = function()
            return buff.stealth.up or buff.vanish.up, "requires stealth"
        end,

        -- (L1832 review M7) as Gouge: its points are the handler's only, no point fact; wowsims has no cast for it
        now = function()
            removeBuff("stealth")
            removeBuff("vanish")
            applyDebuff("target", "cheap_shot")
        end,

        handler = function()
            applyDebuff("target", "cheap_shot")
            gain(talent.initiative.rank >= 3 and 3 or 2, "combo_points")
            interrupt()
        end,
    },

    -- 65 energy (Dirty Tricks -25% a rank), from Stealth.
    sap = {
        id = 6770,
        copy = rest(SAP),
        cast = 0,
        cooldown = 0,
        gcd = "totem",

        spend = function()
            return poised(buff, talent, 65, 1 - 0.25 * talent.dirty_tricks.rank)
        end,
        spendType = "energy",

        startsCombat = true,
        known = knows(SAP),

        usable = function()
            return buff.stealth.up or buff.vanish.up, "requires stealth"
        end,

        now = function()
            removeBuff("stealth")
            removeBuff("vanish")
        end,
    },

    -- 30 energy (Dirty Tricks -25% a rank), 300 s (Elusiveness -45 s a rank); a Blinding Powder is the client's to check.
    blind = {
        id = 2094,
        cast = 0,
        cooldown = function()
            return 300 - 45 * talent.elusiveness.rank
        end,
        gcd = "totem",

        spend = function()
            return poised(buff, talent, 30, 1 - 0.25 * talent.dirty_tricks.rank)
        end,
        spendType = "energy",

        startsCombat = true,
        known = knows(BLIND),

        now = function()
            removeBuff("stealth")
            removeBuff("vanish")
        end,
    },

    -- 15 s, 300 s (Endurance -30% a rank), off the GCD; no energy.
    evasion = {
        id = 5277,
        cast = 0,
        cooldown = function()
            return 300 * (1 - 0.3 * talent.endurance.rank)
        end,
        gcd = "off",

        startsCombat = false,
        known = knows(EVASION),
        toggle = "defensives",
        nobuff = "evasion",

        now = function()
            applyBuff("evasion")
        end,

        handler = function()
            applyBuff("evasion")
        end,
    },

    sprint = {
        id = 2983,
        copy = rest(SPRINT),
        cast = 0,
        cooldown = function()
            return 300 * (1 - 0.3 * talent.endurance.rank)
        end,
        gcd = "off",

        startsCombat = false,
        known = knows(SPRINT),

        now = function()
            applyBuff("sprint")
        end,

        handler = function()
            applyBuff("sprint")
        end,
    },

    -- 30 energy, 30 s, a 1.5 s GCD; keeps Stealth.
    distract = {
        id = 1725,
        cast = 0,
        cooldown = 30,
        gcd = "spell",

        spend = function()
            return poised(buff, talent, 30)
        end,
        spendType = "energy",

        startsCombat = false,
        known = knows(DISTRACT),
    },

    -- 10 s, off the GCD, no energy; the points move to a new target, so the player's own count is unchanged.
    redirect = {
        id = 438040,
        cast = 0,
        cooldown = 10,
        gcd = "off",

        startsCombat = false,
        known = knows(REDIRECT),
    },
}))

-- Both Instant Poison reminders use the same bag item. The priority supplies the destination in the label.
spec:RegisterAbilities({
    instant_poison = poison("Instant Poison", INSTANT_POISON, 1, "instant_poison"),
    deadly_poison = poison("Deadly Poison", DEADLY_POISON, 2, "deadly_poison"),
})

-- (L1808, owner "Setting per line") the health threshold of the packs' Evasion line (the
-- def-int-beyond-wowsims review's default, 50%): a 1-100 slider on every spec
spec:RegisterSetting("evasion_health", 50, spec:HealthOption("evasion"))

-- The hand-built lists this file shipped before the wowsims.com packs: a saved choice of one falls back to the spec's
-- default.
spec:RetirePacks({ "Combat", "Assassination", "Subtlety" })

-- The three priorities, written by `make packs` (tools/make_pack.lua) from APLs/packs.lua and APLs/*.simc; edit those
-- and run it, never these blocks (tests/Forever/rogue_spec.lua checks they match). Pick one with
-- /hekili priority <name>.
spec:RegisterPack(
    "Combat (wowsims.com)",
    20261128006,
    [[Hekili:T3vwZnoos6Fl6f1sXuHSLTCvEQOKJyMENz6EI(kA370VjkAsijUMIubpKBVHc9BFtacqcacaEykvw9YxQsMhi)sG8cGazUy6IFBXJU2jOf)0nxFZhNo9M7V(6pU4XKx3Hw84oBNNTxd)iWEl8VFB42NStoUC0lHVe7TnEIt42X4N6v)qBxCl9uQNFY3hS4jLnA8oKZIh)1F(F9F)p(SdPTw84gpxxu2lGID0qJpFCzYg0XL0RD1QWi0Eu0XLUOv2P(WJ)3(LF44s4YhxM3aPExHjy8vrHRtrx5Ul(k7D(XxrFNjWFm5)jomy8hGwpYoi2hqSl87qm18IpU021nm4BGF8m614jhx(FzNy)zfOy0p(9)g0iBss2f)5RUATxYM0NWa)kPhDm0Ma0SF66vxFnA2kN7VfA2FaULVxW6Jl3f5fg5L4HIXmJVF4lug)3d)9Jl)Nm6To1ZL8irHBX37LniBa42bW)89oVEC5)b5fetVqAmI2i)kUFaZoa36fGzvO)X3pgZ)2(OGe2R8cYExyaMJ)n87fNgNqFb4fH)11ElivKd3xzGnMsODEbKNgq9Ja3FCjwSWfAUFj0d6WHMbT1lWffXiiY2zd0)b)gdVDrOvOiuGdcFT9zW3d47WxcOCbakusc0NHb5JiFKtcPd0(4sFV9Wp)aUNobl((Kp80)0V8TWRNc99HRoU0HkI4ydTNdU1SXyY2f4Khtq2(jaAW4eUCM8ja9iVT2rVobe3Jcx55dQd2arXDtaEZAX5XzV8hG(CRWvRSw74oF6h8wnNE)RhoG(ii3j2((djIMwqdSZoczrV3X)DPw(Vm)Qx889TscTItJ27ThHB1S32g4yK6goojLmsOVbdxzbVJfiFgB)mkOwTk7HTCcdsIc9v38G2S9oODIs8ItQv7UnCpAligYA3HpLUA1eH2zIlwgqj9Itcdqa02wbTgrAvxpISpw6WAhrQCs6UdLUf8BKDmcU34m0Ktftizdi6HISCsJIRACQefjVeqpk54BkdKmYENNRveAnkafzJVVKmiMe(2VA9ec0tN)XRlGfOeyHBjWYsgnl3wMimO1y5JE1cmGHKOY9eQKeUETpGDqNoig6bIhQHUyYT27)f6y0toWSwIniHKnKjXJqhiYF(pcMQoU87aBjI8y2RmClCBlSLMjXaTE46mANFvlWSd8)zcAm1tYBAHFM5tvJlxOBW)1VEW6M2cRFE1kdOc)0Laf7IgWe8i6Gungb7mmnQeOMEOmohM7kjVvYU98VXonj8BgRMrEY32fSf6Ngf9AbqZ9vY6q8TXwGT2Lck7dO2p9q(ASjd)ElY1lrLk8BGgDTJPoYD0jXj05X1ZxBhoNn3mNzNlNfxk1Zm0P1I9uE0uTD6tlyUPzGPZmqBWPr9gJ6mK01Uka4VHOas0FlB3n7MtEoatC6FSZj5lZZPa3RBTPK5x8vGhdiVApf1R9lAbfK4zpNNXn1OmFeq)hTdzpYkXoAnkHEbuWAy6GmVrBHzJHO)oBkyGjjq3fEa8BYMZOLxayXjkDxcRFE)oRSjwoEOlImu5yhJXk2mLK9mPhy)nZVwe6UbGbK4nHjVB4aoxGylWL8smid(tCGrIDeONn6DG1ufxhlXMtcoELkkZAj8aiTnCcd9X3m7AqqgGwF8dZLqj96hk37oD8qCFyiwCpijEc4OaMGEYdIkS6L4fTIFlXk(abzu9drIDu1wjqKKZ6isw40xYP3Dfrtj0I4akq)btqZ1oyn4CsL3z9o6r7TJneoijupJTFCOFyHyX6nHXjGb(4KiVNrubeceKUdrmRwaPARn0xLAMHzUnps2d8SYacE5zOXA1w6AMrCuvd8l67XQ8qqYXquW61OpTymtYtuYUUcgd6kjJviWSGgnG2zPndAkdwFJ36nWegG4etKTZwkwsVDaWLTgTk0jnotY1KGi1yoBkvWWmkc4hSjuzGXy7XdjHC(6e)WhMt7vPyyId8V8yZE7tPXCYsH7qbyRzzDedhPYG7xMDq1LNpB4GSLWDIxGxIhey9Eee9l2rJ7yUOdDTxJfdYi4tOnEbU6gPO6IuXN0iItRrmQSDxeeMTRvgtWivMWc4gbMCgm0ghJNhdppx4etlFRMTl5(S5(l58lw4Xu4vKDLcVdwk8qw)YeVyApeXNdObII488tKLfy212rrHGWhN42PEKwC0k7VOWGPQq)ZsQkVteh5H0taHb9YNAMSYD1NaO9EXo45HIAejEy(m(wzBAINVP2GASJ(yAqTyGnGgu0gW4tJWLyJed99X4z1Nz0(n0s452qFATRjfOzKqFgHHq)WqxRvPrVAm8LwyQL9SEbo27SDWRzg42yKGgWbo3mGRh0wpee17nhY9RZIqZlinmn2kRTfmIpJoTXcgPKMZtiWAx0Z4V60fopMZiLJb1pnafB5dUEtUW5sEwPmFcbY9S9fkh(xzCiHjkXBA9h1A2sGbgQisrRayUpfZ(1GROo0bJcVADhlBIjnhN1PHbJb69ChWxuZ44wdAeWZXguKOHCvFUJ3i5Kf2fg5CHoc887HwuiWKwttQMYgVVm)URlchm23ZbM(ra0MWp4N1J0DWRj)inAPcAcJRkgJwZcQJg528q2XJByx70i5BopYwAOPhgOJvRWGKO0PqR3HQHs2oBlwhAOp4lZNwNf9cVaGG92oK3eTQoqZylZ(WkF7xWt1Yc9hiNuYOn1obZmlfHsRoyTfjWI9kTrjeJOtiWSKGK6CNNQjEbNuOHr5IYZbN7rWtdVZvqvABF(D6STZexPZi4WikjkI7Fif4SParxyNbYx21loBS2SVhQSYU0ahqualf9syAGBCUlLXNeNkYFagENmrHHBRXCpeD12bysnj17xxuRHUIC8QlSlvArXkpVW2aAfyvu6PQjo2reDGEQwEE6NgAo8RTAsTME9zJ3hm68Y9vT4wQdWf4ePW9XouOwcY3jlmUd7fHT(e0UjEQU3g7fSShMrfRHnLizkOQiTMhTStd29jEm0nmL4Tf9a(7JjXr8OoBB0KTZjWGLbGmUHb18Vrh9YKnKQX210IRKte(a3PKAK2BXwRdURdDzTheMqro)kCpkxN)A5R6c5LQajItrz0inTYqyaz)KPCxF8boKk9WDptmMtiSPTPj(3W6q1UW(AuNDxqHXd1nmOm8KrJyFqINcdtSEoWBfe(oCZhGyV0DNzAVZTAVZnkUt(6zR0YamPSClkFz(9xJLWEpawrqv2qSCiBgmmdcXmnm6korvygO4Qfs10RsLNZFyP57lzQs5DZSwjFlqS6GACzSTYXN8TztjwMbWtqd3EJhxbkxHxPrl2SkRIoJhRb(IxJ5tF8bHfaCCflHYiUX)wVii5JV8RKQuShvz4Ux45DUWt98RRUJ3amZg30iLmuRxyENI53jR1kAofYJJ0lRYjuXFV8gTnQg9I5xAI5QSr21Xn2RKiQKGFXoQZ5Da30RYFHPYB(Bzxm6PURxVWLbHha7Vvb(wkv3sH6EP6lnPAtoYuyLK6kJ)oCoZuAwTxVyCMVR61tCI53Mb7E15lm15QCs1wHi6j)y60z9YexCYeKhvH0GQMx54ZjE4PRhj66bIEj(lmjECE4jXhzLGuj2pIF1mNEx(wIXfzNSXARD0Z5R7TAaX963Ch8mc)DXalx7LnMs)QICxpZjR6Va6TQjE2Mhi7k9(OVeLoRiBnO77c1pmFznmxOMRBu9H5ZAYoAOFe)D(iUI90zXxAMS0Q4tGjoLzKFY3O3Ty75y(7dJ30UdK2FM4J5(i6zndVTsWPxfxp0xM)XX1y3E2O9utVe47Cjq9BC6rQMJpdHZ1TfXNcIwImdiv1hXXLMyHPDzTM9Gm3GxZ3N0gxETbzrWYFJ(VhYfOqL4gGFKs5i8EusTa2mgfz7u1mCmw9JJ97P2f3ydtFdg(P3lgfHbkwjW2fLV1uZ7ky(sZ6lKCWMV6x3sMSwJ8xQIzgmF2bXDP7bD8wVoW7BDGYhZaD7M58rbXTpS0gno3l7mfge7dm7YvqH)qDuPiIWGLsaiTiqQFObQhN1mI0orfrO(2(8cFzU(X1XQwOlrJO96hxW6hINaPEnKwPHmm)l3l4Kr(CZNhpZ9JpWcqsktnXIpIBa7t317s6pvQCkojA5D3IbLNV9S5wMkw3sVEAZ1t71J(tUEutgE1PcPut8GgfXX14CF2lh9EuoAXJ7rr4dcUurVXhKPIjvzNS6od8ZFIu1DOUMx83x8i3A5HVjTYIS4rQO1IhDI8abtpB4xHniHTVibaJeTyTTucCNNgzTLDLjYDCZFRPMxkXU3iAiNG3XeBMgIjKO2BevQBIFht970q98m3AnPSPecFJZi8yG9rDaJpTUxtWvI(ovKP4Xa4tsaqidLc476YeVUzgE9khLFbmuU3muU)AUgaXLO55rylZV8yY)xLiVk2ExNKZ2HEcsoqFXJf5gE9DwEc5sDmsNE9zdQ30iOkK)5jiv2CPbKkF8vjaLDXQs(85WmpTY3eukBOTBqPQetFBYm9nH3uiSiBMx3RYLcW57bQobrxoD3tORSfFt01lpvG3Cs7jNj8juxNfFCA8GNgN8emFTYW8swYvKJ8jmLoVfCz)23F8gxChyGxYLklC2szd4oj95xefDTYF(nkb6tgtQWb6TcoqBxwSVE6SyWuHl0zNCWWPiJXJSpv5OlURIqXuaQwMv(jXtl73uhNqZluLDeuDEzVgPLD95LDciR7mmuaYQnywvY8VBZM)vWPYUDfLoEueRLhmAFg83aUQS7gdCzxQkeR1PMvx5O6KF)FRSHU5KrkjavOg2o)iTV0aqaSStDoxDMeKByg9QovdaOtcVVUiDTANLt2ZtqUop3zj52YY21mfUFqZ(6O15WDDJWTQKcOSMcq6oKDAY6okC1xzxI6EKsrB0IWl4cJqUAduv5gWu9gOubhG0ti7X(mkiioyM9xgsZZfJs0RYPdG5ezF9VxfXjl9LCKamWYs8EvcxnlzC1uw29EHHz2w5Qv0(H5ZinVU1mKTO0v24uB4MR4besPB9dlwV7kjMHwxNZjPL6)Tqcz3j6mKZvefktUyUYNaPvLn1RRvls0hAIZSfUTypRXSvVU0vFvPC5AuBfiDaYg312bKN07UK7ael8cKoazB6AJfJB)3Eb3fuQQmq6eKDhOTtG81zUazFfLSbmJpRQfNT1mMalmurS)DqjBOfEBRiUGzvTeWTU)WupG5GCpjCplohbMxN7ysEWSd7lO(IeQbeeaOZjnFsaTZXHSEfbj6COl9vD7qWqvwRvvJOXLncP6gbHf1TOZMITR1CN6OaBzbLOIkkH(skrvwmZ6yKJjQZ6eKTR3Ayo0qhGHYjbNgTWRkzgqoKOoJ)f9jmqZyF1hbXwuWjAyfNGBDrYOHuxuDdAQ4Cu1HDJQHm3(Yr(8xvJdGfHR0nP4U0IGUkyHoVzYLWI3f1WcCV1D6MvEx7Tu(J4Y790qXTGGrDZFxmqKoeSQXI(OFevDfR6fkk7feMQ5RAqByhfCHOOiblTzzf6i0mqbC0f2I(vk60agf7MWZRskP3q7gPQQvL5S1PC2lTgK(f9b4CIkTgvmRR7Q7IWKvXkeaCXhDs4yY1KkYrxxsoiSKCecmwGRgDiWhmOjuRoQBX6GqX6UggQxkVCaOOqrKVHvBDH8adWpw3pOTgaAeH59tnP(yOeL6CzQBoOnkloxR04CNXFvu)pm3OQ6BK982SflTLrORcinDHcQOQHuxARVSHqqL2VcGCeHgRNigQrhgkshgQshDqnfXCrf5SIyrKDglSiT8io02Z4W5(qo05NYHMDmhKoNde9jDXVzyr4AuDh5DuHhPx46ClC92(YNvLELnDI)Ygy1ihnuBecc(R7QYUaNCxZRubNOsvqVUW5wxq3oCYKH2opS3EfPwvbtQDh07cgQ3YWLLLH6(Ho0T7qQQggyOCoyU(guzboOA9I2k83wz)EH)lmHFTBs0A4wSULcL3uTq5)xP9uJkIYzJPBi07v8VOu8)uDxPA9E9ATCg9e)92RBk9snNBPMAFw4inMG8IksRC87Kp811Juv1YnEGQxR4YsROUFZiUsWI0NkHBjDRO4ROgTCVpU6Ru)YVsJR)kQPF22yj7k9HdCbkcx3KsHqDAHxiw3xzRxo4Isoq333TW(qvd6N0c4sVaX5wGWWr8UIY4YFQRJl9cINtbrZBv9pzyZ(PA9ky4(SwHx6fy(QiWy6uG8P6UNmvFehAErIPghsbZl64jPmX0lzEoLmXYD624SQpek6RImnTmYCERJm59tN9cjJCLKPBkLm96jNB9eDFCk9hTNklscsBl(VkLAMEbPZSG096ohBQoovvkcjowQeBslhMMNsxg8xZawlfMKG7B8Z204S4VOP4ELOlxLiDNAe1NdWE1O3GAulkAnvv1AoFLTMk7k71m7yntTj1e9hc08bJtsvTPxDUcVI9kBxSkB6oxEvEIRR3OVo9mLQRhoB1(ME5SZRCwc5tTMLZjw0xMBQfn6lZn9L5MW(YCtFzUPVm3K((Rm3WEuZj6q5foc0eX(nS2LIZb)u784uxdHg1TK2ODxl1CIsCndDqBcJw843HE2Z374Yr)ZWieOJN55EX)3]]
)
spec:RegisterPack(
    "Assassination (wowsims.com)",
    20261128006,
    [[Hekili:T31wZjoow4Fl8cduBxKqAs3z6Qjvn71z2AUvtMDN3W4ylaVXytzzNmzlk(TVhjlBljljFjgAyw)s3eFrNVJ05MKLoNftx8RlEW1ogT4hV56B(W0P3C31x)Hfpe)6o0Ih2z78K9A4hb2BH)9BWyBm2lWo2lm4WYrVe(c2BlEIt42XKh(v)qBxsd(yINF83fS4rLTnEhYzXd)Yp9p(x)TpzZ3KlEyJNRlk99qyhZu8thwgVbDyj7AxTkmc9mk6Wsx0k7e)4dl)MF(7pSeUm8lP2jX7kckWxffUobDL7o8v278XxXE1jWFm5)Gddg)oGir2byFGnCHFhsiQh(WsBx3WGVc(XtOxXtoS8VAhB)jfGz0p8D)k0iBIJ3H)0vxT2lEtYJe8FL0JogAtaZ2pE9QRVgnBLZDVhA2VhULVxW6dl3f5fg5f7HWeEY3p8fg))BH)2HL)9m6ToXZL(irHBj37LniBa42bW)8DoVEy5)g5fGzxibJynYVq6hiSdWTEbewf6F89Xe(32hfeN9kVGS3fgq44FL8E4eCm7fGxe(xx7TGetoCFndSygH25fqFAa1paC)HLezfxO5(5qpmzSjcT1lWffLrqKTZgO)d(nbE7IqRqrOahe5ApNcFpGVdFjGXfaOqXXqFgbKpG8roX0oq7dl99Eg(57i90Xer7h9HN(h)5)c86jqFF4QdlHrMhjJdo2q75qAnBcMSDbo5HyKTFmGgcoHlNkTcqpYBRD0RtaDGOWvE(GQITdrsdpbWBAlohN(YVd6ZTcxTYATJ78PVZB1C29VE4a2JGCNy77pKkAAbnWo7iKf7Eh(NLA5)08REXZ33ko0cNe9S3ZisRM(22ahJu3W44e6iH(gmCLf8owG8j2(juqTA1Sh2Yjmiok0xDZd6227G2jk2dhxR2DB4ZOTGyyw7o8XKvRMi0otCjYakPhoomabqBBf0AeTvD9OY(ePdRDuPYjj72x6wWVr2yeCVXPOjNkMqYgq0dfz5KeHRACQefPVeqpg54BkdKmYENNRveAnkafrnakjdsiHV9RwpIa905F46cybkbwKwcSSKsZYTLjcdAnw(OxTadyijQChLkXHRx7dyh0PdWqpaEOg6si3AV)l0XONCGzTyBqcjDitIhHoqK)8FamvDy53c2se5X0xz4w42welntWaTU)6uANFvlWSd8)PcAzQN030I8mZNQgxUq3G)RF5G1nTfw)0Qvgqf5PlbQSlAatWJOds1yeSZW0OsGA6(Y4CyURK8wj92Z)k7K4WVASAg5rFBxWwOFsu0Rfan3xzwhIVnXcS1UeqzFaZ(PhYxJnz43BrUEXQuHFd0ORDm1rUJokoHonUE(s7W5K5M5e7C5K4sPEMHoUwSNYJMQTtFCbZnndmDMbAdonQ3yuNHKU2vba)nufqQ(Bz7UP3CYtbeIZ(JDoXFEEof4EDRnLm)sUc8ya5v7POETFrlOGep558ePPgL6Ja6)yDipJSITJwJIzxafSgMoyM3OTWSXqSFNofmWKeO7cpa5nZMZOLxayXjkzxCw)8Z7SsNy54HUi6qLJnMGvIzkj7zspWZ3m)ArO7gagqWBcJpB4aoxGelWL8smif(tCGrIDuONo6TpRPkUorInNeC8ktuoRLidGS2Wjm0NCZ0RbbzaA947NlHs213xU3D64HK(WqI4EqmEc4OaMGE89IkS6L4fTI)EQv8bcYO6hIe7OQTsGijN1rKSWPVKtVBlIMsOfjbuG(9mbnx7G1GZjvEN17Oh9Sn2q4G0q9m2(4q)WcXI1BcXXGbECCK3tiMacfcs3HkMvlGuT1g2RYmZKzUnps298SYakE5zOXA1w6AMrCuvd8l67jQ8qqYyiky9A0hxmMk5jkzxxbJbDLKXkeywqJgq7S0McnLbRVXB9gycdqCIXY2zlflP3oa4YwJwf6KGlPcXSDNndkyuffbWNyXugh5CjnaZxN4hE)CwFiJItCG)Lhj2BFmbZj5eUdfqSDLY2dhPY86NNTx1LNpB4G0fSDIxGxSheg9ZiiwxIBf3XCXc6AVMmONsWhrB8cC1nUW08ycljruxuJYOY2Drqq1UwPmrgPsfnaNgWuXGbsmMmRfEEUWLLw(wnBxYzzZ9oY5fSW)OWRi74eEhIm3(0(LjEywpe1ddOVHI48ZtLCfy212rrHGOwjHRJ3iT4Ov6FXGrMIb7plPyCMioYdPhbcdUdESzYk3wFcGE2d7qM1jQrK4(5Z4BLTjXE(MAdMPn2JPb1IHXaAqrBaBpncxIncg67XK5WNAI(n0sKzYWEATRafOzeZEgHHq)WqxRvjrVAmyL2yPL9SEbo27SDiRqg4KyKGgWEoNkGJg0wpeeJ7n7Z9INfpMxqsyc2kTThZBeFgBsIfmsjnNhrG1UONiFJPlCEmNrkhXPFsacB5doAJVW5sEwPmFcHT9K9fkh(1zCiLjkXBA9h1A2sGbgQiUqRayMofZ11GROo0bJcVADhlBIjnhN1XHbXa9EQd4lMzCsRbnc45ydks0qUQpUXBKCYc7cJCUqhbz28qlkeysRPjttzJ3NNF71fHdI99CGjBeaTj8d(54iDhYkWpsJwQGMW4QIXO1SG6OrEFEi7KXnIRDwK8nNhZwiOP7hOJvRWGKO0PqR3HQHs2oBlwhAOp4ZZNwNL4ISCFG92oK3eTQoqZyBM9Hv(2VqMQLf63roj0rBMDImZSmekTwG1wKGi2R0gLqmIoHaZsdsQZDEQM4fCsHggJlkphCUhHmn8oxbvPT953QZ2EM4kBgb7hXirrC)dzapBkqSLXzG8LD9WPJ1M99WKv2Le4aIcePOxctcCX5UugFuCQi)5w4DYefgUTgZ9q0vBhGj1KuVFDrTg26VXRUKDPslbw55f2gqRaRIspvnXXoIOd0t1YZt)4qZHhz1KAn75tgRnyuNYCvT0uQdpfaQuW6e3bm948DDsg4j(aYwDbwVapvF2M4dRS)HrfR3mJiPQxQiTMhTSj)S7tT3RBui2Bl6EY3YsIJ4rD6wEjDxoqaBgas5MmOM)90yxMU5rn2UMwAKCIWh2nJuJ0ERSvQG76qxw7bHjuKZVc3JX15Vw(AMqFPkqI4emgnstRmegqEEYuURpEphsLE4UNjgZje2020e)ByvKAxqBgiwUd(rJYws)hddJTEkWBfeamCZ7HOx0DNzAVZ71ENBuCN8vewP2jmTMCT6pp)URjJYNdGveuLngkh0JbJJGGuMuoBnBycTduC1cjl2vzYu5pS0mMLmxO8UPwmKVfi8SxnUm2w54t(2ztQuMbitXH0EJhxbkxrwRoRS5LvfDgpwd8fVwMBZX7fwcTXvSieJ4g)B9YiKp(YVwKsU3RY4zVWZzUWt98TQUJ3amth306VtN8dVJP87K2AfnNc5Xr6Lv5eQ4VxEJ2gvJEX8lnXCv2i76y36vsevsiVyh15CgWn9Q8xyQ8M)AWfJEQ761lCzq4bW(BvGVLs1TuOUxQ(stQ2KJmfwjzUY4VdNZmLMv71lgN67QE9ehz(TzWUxD(ctDUkNuTviIDsjMoDwVmXfNmb9rvinOQ5vo(CKhE66rIUEGOxI)ctINK3AI9rwXivI9J4xnZP3MVPsCr2XBS2Ah9u(6ERgqCV(n3cpJWFxmWY1EPJPSVSh31tDYQ(Rq(E1eNFZo27J(su6SISBGUVlu)W8L1WCHAUUr17NpRj7QG(r8Z8rCf7kYIV0mDPvjNyrskMi)SJXUBXoGX83hMSTxhiTdhjhl8rStRfzRDqshjUEOpp)dJRX(LSr7RLEjWZCjq9B94rg30V62K1tbrlrMbKQ6J44stSW0(uwZU4LBWR570yJlV2G0iy5Vr)3d5cuOsClKpsPCezpkPwaBwgfZ2mOP4yS6hN43tTlUXgM(gm8ZUhgfrakrjW2fLVdWZ7kY8LM2xi5GnF1VEpDYAnYFPkMzW8z7f3iS71XB96aN36aL3O(62rX5JcIBHxPn7BUx2zkmi2hy2LRGc)XIOsreHblLaqArGu)qdupoRzePDIkIq9T95f(8C9JRJvTqxIgr71pUG1pepdp9AiTsdzy(xUxWjJ8jpppEM7gVplajPmBuw8rCdyF82Exs)HsLtXH9kV7wmO88TNn3YuL1T0RN2C90E9O)GRh1KHxDQqk1e3RrrCCnoAL9YrNJYrlE4zue5Oulv5y8bzkmTI1KwNwGF(J0kydZ18I)8Ih4wlpYnzvIJfpWeTw8GtKhiy6zd)kSbj48fXayKOvwBlLWZ5PrABzxzIpN08V3uZlLi0BenKti6eIntdXesS5nIk1nrPtO(TAOEEMoTMu2ucuVXzqDcW(GoGXNg0Rj4krFNkYS6ea8rjaiKrpb8DDzIx3mPUELJYVabk3zgk3DnxdG4sm78iSL5JDc5)AjYRIT31j54CONGMZWx8qrUuxFNLNqUhNG0PxFYG6nncQc5RDksLnxAaPYhFvkqZUyvjR9CyMNg2BckLn02nOuvICVnzY9MWBkewKnZR7v5sz289avNqLlNE4P0v2IVj66LN6SBoP9KZC8uQRZIpjtzWtJJEczVwzKDjl5kYP8uMsN3cU8h75hVXf3bb4LCPMfoBP8PBNKU5lIIUw5B(gLW5PJjv4a99coqBxwFVE6SeWuHl0zhDWWPitWJSpv5OlUTIqXuaQwMf7PXtl73uhNWYSsLDeuDEmVgPXC95XCkiR7mmuaYQnywvYVVBZ(9vWPYUDfLoEqeRLhmAFgV3aUQS7MaCzxQkeR1PMvx5O6Kp8FRSHU5KrtH(vOg2o)iTpv6tbSStDLQNnmfzvJKNp0Jq2ex0(rTtPj95PWuNB60CcBzyxZmE(EnBIJwNYZ1nC2QmWVYuWpT7q2dzw3rHF9k7su3Juk0IwelbxmdYjN)QYo)Msp)LYp)0Ecz3ZNqbbXbZ0)YqwrUyuIDvoDacNi7y)CveNUoxYU9ZaBwISRs4Qz9HRMYY(YlScNTVTAfTVF(mAZRBbcZwb6kBCMbBZfiakP0TyHflUDLeZqRRZtK066)wiHSVdDgY5Q5aLjhMRAdqBvzt96A1IS6rh61I9SgtU76YU7vLHIRrPiG2biBCxBhqEwM7sUdqSofq7aKTPRnWlUnB7fCxqPIyaTtq2DG2ob6NI5cK9vuHdim(SQwj2wZycSWqfb63bv4Gw4TTI4cMv16926(dt9aMdY9OW9zX5iW86Chtt6LDyFbZxKqjtGcaDoP5ZiODooK1ROirNdDPpHBhcgMYATkYcnUklivMfOSOUvy2uSDTM7uhfylR)cvuag0xbgQYIzAhJCmrDwNGSD9wdZHg6amu9f40OfEvjZaYHe1z8VOpHbAg7R(8g2I6ZqdlqdCRlsknK6IQBqtfhAQoSBunK52eoYh2QACAROCLUjf3Lwe0vWh05ntUIpCwuYhi9w3QBw5DT3s5VylV3td1cckg1n)DXar6qWQgl6J(ru1vSirOOkrqzQMVQbTHDuWfIIIuS0MLvOJqZafWrxyl6xPOJdyuS1b7uLukZQDtrv1IUCY45UUsuqzB9HNCKQefvmNPBR7sOKwGheaCX3hs4eT1KcyrxxblOSKS)9mwGRKwiWhzqtO0wu3ABbLI1DfiuVqC5aqrDviFVL266EbbGFOUF7zna0icZ7NAs5Kqjk15Wt3miBucxUwzC5oJ)QOCzyUrv13i73Szl1zlJVwfq050SuKtglYggkCfgQCfgkDfDqH2WCL24KIyrKDcR2gTCF)32n()PEN)35B9)MT3)L28)u9PwSyvnQyCCgvno6fUo1cx197owLFFndmgyI0bwTEC1jHj4zSRQfbCYDnp99FKYF)96cNADbTBmkdgA78am7vKAvz9O2DqNfmuVLHllld1Dnq0TlkQkX(BOghyoP)xzw)VA9I2k83wz)EH)lmHFDRwwDClw36dYBQaH8)vAp1OmHCYy6gc9Ef)llf)6UO16961A5m2XG7Txmr6LAoXsnFSUFjH0gtqErfPvo(D0h(66rQQA5gpq1RvCzPvu3JnjxDjr6tLWTKUvursuJwU3NussQFnjPXfLe10NFdk3hoWfOiCD)aJcfVeEHyDFLTE5Glk5aDFF3c7dvnOFuRQj9ceNAbc5pqjVBlZ12K)qxCt6fepLcIM3s3Fu)zZ)8PSN0lW8frGX0PL4J19e0Q(Oa08kNsn2m)Mx0XJsTtPxY8ukzsK70LvkuFyn0xAvAATv50wCvY7No5vxf5YRs3uFv61to16j6(4u6pcmvw5aK2a6FrQ)k9csNAbjDNoovh7OkfHehlvInPLdtZtPlT2RzaRLctsW9n(zBACQTx0uCVs0fRs0D6o0KQpVC9QrVb1OwujxQQuUC6QLlv2v2Rz2XAM6o5ugonL5dghLs9sV6CfEf7v2Uyv20MPDQ6OlxVrFD6zkvx3FYkim9YzNw5Sy6NAnn3mSOV2VulA0x7x6R9lH91(L(A)sFTFj58R2VK9OMtiGYlCeOjs8ByTlHKy6z25j5agknQBDEr7UwQ5eL6Ag6G2egT4HVf9KNV3HLJ(7Hriqhp1Z9I)3]]
)
spec:RegisterPack(
    "Subtlety (wowsims.com)",
    20261128006,
    [[Hekili:T3vwZnUns4Fl6fhPANs2YwEMjtnYvTxzt2kxvu2nVjkksijUMIufpSJ3sL(TVnabjbaXbjnLgRS8LzK5b6VgOVaiq3lMS4xxm31obT4hV9MBF)Kj3(XBU59lMN8YE0I57TDE0Ed8Ja7DW)opDvIpk5LJlh(C4ZXE7Ih7eUBe(5EXp02f3wRs98t(UGfRK2SX7rolM)l)0)4F93)umT1wmFRNRlk7vqXokPZNoUmzl64s61UEDye6ju0XLUO12P(jhx(N)5V)4s4YhxY0ePExJjB81rHBsrx7Up(A79(XxtFRXWFm()ehgm6Dq7hzhe7d42f(DiMEEXhxA76gg8vWpEe9s84Jl)B2j2Fscog(dF3VcnY2KK9XF66R34LSnDfg6xl8OJG2eGR9QBwFZnOPRD(4DqZ(9WT89c2CC5(iVWiVepumMD89dFMY6)w4VDC53KtVnPEUKhjkCh(EpVfzda3oa(NVZb49)nYliMEH0yeTr(fC)aMDaU1laZQq)JVFmM)T9rbj5VYZi79Hbyo(xXVxCACc9fGxe(xx7DG0rbCFjhSXucT3lG80aQNdC)XLyHdxO5(5qpOdhAg0oVaxuuobr2oBH(p43y4TpcTgfHcCq4R9ug89a(o85akxaGcLKa9zyqoh5JCsiDG2hx679e8Z3H7PtWIXR8HN(h)5)k86PqFF46JlHrMv4XbhBO9CWTMngt2UaNmpbz7NaObJt4YzYOa0J82zh9YyqOpkCTNpOwydef3nb4nRfNfN9YVd6ZTcxV2AJJ7SjVZB9m69V5Qb0hb5o223)kIOPf0a7TJqw07D8FwPL)tZU(zpFFRKqR40ON8EcHB1S32g4yK8goojLmsOUbdxBbVJfiFgB)ikOwTA(dB5egKef6lV5bnA79q7eL4fNuR2Dx4tODGyyE7E1Q01RhZ1oJDXYasPxCsyacG2od0AiPvD9iY(yPdR9ePYXP7pu5wWVr2Xi4EJYqtbv0HKTGOhkYYjnk204ufksEjGEuYX2uAizK9EpxRi0guakYgFFbzqmj8TFXAfc0tN9(BkHfOeyHBjWYsgnR2w6imO1y5JEXcmGHeOYhjujjCZgFa7GoDqm0deFLc6Ij3gV)l0XOMCGzTeBqcjBitGhHoqK)SFamvDC53c2s45XSx5QDWTTWwAghd06HBYODXvTaZoW)NjOLREsEtl8ZmBICC5cDd(V8Ldw32wy9tRxRbv4NUcOYVOgmbpIkivJrWodtdRaQjhQIZRkCLu0kz3E2xzNMe(vJKZiR8TDbBH(PrrVuc0cFL5Di(2ylWw7tbL9bu7NEiFf2KHFVd56Litf(vqJU2Xuh5o6K4e68465lTdNZMBMZSZLZIlL6zg60AXEclAmBN(0cMBBgy6md0ACAuVXOodjDTRca(BjkGe93Q2DZU54hdWeN(h7Ds(8SckW86wBRy(fFf4XaYl3tr9A)YwqcjE0Z5rCtnmZhb0)r7qEczLyhTbLqVakydmDWCVr7GzJHO)oBkyGjjq3fEa8BMpNrlVaWItu6(K8(5N2BLnXYrx5Iidvo2XySIntjypt4bE62z3WdD3aWas82WK3mCaJlqSf4kEjgKb)XoWiXEc0Zg9oK3uLxhlXwqcgELkkN3s4bqAB4eg6JVz21GGmaT(4hMjGs61puT3DYORW9HHyX9GK4XGJcyc6jpWRWQwIN3k(DeR4d4KrvpeX3rvBLaEsoTJizPtFbNE3xgnfxlIdOa975cAU2bBaNtY8oR2rp6j7ynHdsc1tB7hh6hwkwSzByCcyGpojY7revaHabH7qeZQfqmBTH(QuZm5MBlIK9alRmGGxwgAKsTLUMz4hvva)Y(ESkpeKCmefSAn6tlgZK84LSRRGXGUsYyncmlOqdODwAZGM0G136TzlmHbioXer7SvIL0BpaCrRrRdDsJROcrTDNpdkyuffbWhBXuehfCjjaZxg7h(WmAFiLIJDG)Lfj1AMDH7rbydAz9fsn5(zEtU27wLgVTkhj0sdL2utpi7YZME1GS1dESxGxIhG4NqqO0yVwUJyc101EdwMkJGRqB9c4MAxPdRMXGtR4QS5(gz8bw6DK7veDBcVdwIJXvor4KtkFJDuuiinDg7TPAVPrKoIS)IcJCzF6Fwr2FfafW86QM17FF9hGrp5f7GNfhQrK4HztzBLDPjE(6AdQPc6JPa18HfSlmkAlOl3iCX3iXWOrmEoXzM8EfTeEMb0Nw5k6a2itOpd3qOFyOR160Ox068VnwUOpRxGJ9EBhSDjWO7qoXTdmgPbd3ODEiiMXBpu4vmp(gVG0W0yRS2EeRrXP0jDvYivftrraCFe)nBUW5XcgPAeC(PbOylFWXvYfoxYYkv5timOhTVq5WVoNdjmrfEtPX)wZw822LeNLvamZHY5oQXUFh6YPorx0AwwhtQ1VZjIbJb69yhWxuZ44wdAeWZXwueVHCzFSGxj5ef25g5CHoc8SJHwepe(6PjvtzR3NND)nLbyf775abVhaTj8d25miCh8kApuHwkNMWitXy0AwqE0i3vmDj84g21oDglnNhZxyLjhgOIvnyqIJ5XRTeymQd1)4n5mqbJtz7Y4OOtRmxPATV9Z(WKETq)oYjL8SuLRCBtuKNzBsQkkxisUWu52ATZoQ70fnXJuGws56Iv(H8oCSrWHwBfGUsJG5NNnPoRJNtiWbKq26Cx5Y7Flv1k13PQzvNHnZJGNKDNBUqQNMz3RYtZW8bQ8jOqjrP2ZOddRCTCDS8jPLRHjEzxV4mfl9EhPkM7tdCa9oSy(ZHPbUXfo9gDsC7j(bwYE1m3GrHH7QXSJ4dgOdWKCsQoYd(1mNUIBS24ZVuLf9s28mBdS13bvD(XDdneNxDfru9RLqhbIbMqXzwrPwlbWzJ3hm88Y9MwTl5bHdCIWusWX6rTfuSxvY5oSVL81qH2nXs1NSXoQR63zy5QutjsMkQmsR4rR6kj)(e)iQgMs82HEa)fWe4iwuNTrzYwBxmyZbqg3Kd1IVch9YKTCQ22v3cavqe2jxqj1qL3kF9yyUo0L1EqOdff8l39OCDXRvSYqKxYas4Ng1WHkALRGbKNgpH56yNWQE4UNjgXie202uh)RzTYA(SvKOLkniHHdhsnCSkmmX6XaV1qeLWnFaIks1DMQ8o3P8o3k5ofReUuTtyYBfA1FE2hVbpk)waS8GQQXqXaN0yCeeKYLYPRmfvODGKRwkzrVkvMQ4HfwxabZfsVBMfdXBbcphKJlTTvb(eVD(uNfza80HWT3Orgq5A8ksALprht0z0ifWN)A5(vhDGBHchzyPwgYm(36flPy8LDfxf8)BY4zVWZBCHN65BvEhVgyMnUP0FNk5hwhtf3jR1kBojYJdvlRYiuXEVIgTnQg9I5xAI5YSr21XU1RKWRKGFXoQZ5na30RYFHPYR)BExo6jVRxTWLgHha7Vwb(wkv3sH6EP6lnPADoYKyLK6kJ9omoZKAwTxVyuMVR61tCI53Mb7E15lm1ztoPARqe98vmzY0EzIlozcYJkrAqwZlD85ep801JeD9arVe)fMepoB3K4JSsqYe7hYUAMtUVyxaXS1zq019woGyE9BVhEgU)UCGLP9YgtRUfDYCYk)RqENCIZULo79rFjkDA4KZO67c1pmFznmZVhaLVl1M2KDvq)i(B8rCjBV1YV0mzPvXNZrCIPi3bt(NCLzNPI099HXBU3bcBjv8HjFy2MaDmERDGtIjUEOpp79JQXgCTr7RLEjW34sGQ3lVd1UlAvTvYNaIw8mdiv1hXXLMyHU9)SIDhmZGxZ3bZAxETbzrWYEJ(VhYfOqf)wtFOu5i8EusUa20CkMVBrZWXi5po2VNCxCJ0m9ny4NEVyuegOyLaBxuX2dTORi3xAwFHGd2Iv)6oYK1AK)szmZGztpWVtzpOI361bEBRduDZ(RAhfxmkWVfEf2SVfEzNkXGyFGzxUckSh6bJIiCdwsbGWIaj)HgiFCwXis7ev4H6R7Zl85zQhxhjBHU4nI2RFCbRFWF0J61qALgYvfF5EoNmINV(I4z(4Od5bijKpKYJpIza7d337s6puQCsonyfD38bLxS9SRCaQ71tBJEAVE0FW1JAYWRkviPAIhuOioQgN9YE5O3IYrlM)ekcFCSfkWm(GmvmPM2KvDxGF(JKACd118I)YI5mRLh(M063XI5urRfZDI8abtpB4xHniTOVibaJaTYBBH0KolnYAlBJPlDCZFNUMxi9P3iAiMg1XeBQcIXLo0BevQB6vht97vq9I8JAnPSU0UEJZ76yG9EvaJn5PxtWvH(ogYh7ya8bbaWLhqb8DtvIx38VUALJQVagkFupu(4nmnaIjDUZIWwMf3XK)RfiVm2EFNKz0HEcsMgFX8YmWU6olpUmwogPtU5Sb1BBeu5YY7eKkAUudsfp(QeGMFrtP49cywK82Bckfn02nOuw6FVn5)9MWBsewenZR6vzs02S9aMtdZvtQ8e6kAXxhD9ks42nN0EI5BEc1vzXhNknyPXjpnUxR84UGLCjzIEctPYBbtEN9ThVXe3bg4vCPMhoBL8WBNKK6lJIUwzP(gLM6jJjgCGEhNd02LR4RNolgmgCHo9KdggfzmEe9PkgDX9gcftcOAzUVNepTOFtvCcn7mv1rG5SFEns(5QZ(5eqw3zyibKMnyAkL53T5mFdCQOBxEPJ58yT6Gr7Zt(AWLXUBmWfDPkrSwLAwDLJQtw0)1YgQMtgjX7BqnSD(rAFc4NayrN6svpByo0QgPCFOhbVjUi9JkNst2ZtGPOBAvVd3MqUk3uNKcEMtOBfDczOPuL3BpOyBI06u3FjVML1Fz6jXWw0Dv(dx6X3iRiNtQe0rlIYGjAcX09VP89FLe(pHBnnbZt4Ge1stAnZ4)LJe0RYpUDNOF08Nop1XzK3uSGR6LLWuw05yPzT8ncvRO9dZMsAEvR4w(s6ASXPwa1xxbiKs1QVvUAXgjMMwxLPDHfk)1qcrJXQSYXuQcQsUyMIuaPvRRTZY0Krh6gG(SAZj8Qsk8MYHU1Ocgq6aenLRSdOiTTDj3bWxEdiDaIofugjdZUx9cUlOsTpG0ji6RqzNa5BBCbY(skmcygFQPL2S1mgVlqjro3bfgHw4A2GR2PMwa1w3FORhqRF4td3ll(WPQChtYIKDyFb1xexLwGaavoPztXMDooe1RiirLdDHVjAhcgQYATQndnU4miuDgiSOQLSvxSDTM7KhfyllBdgQBdQlCdMSyM1XigtuN1jWBtCGcENY5N2k3aZmPZEybtbIHfL)0LN4GZE)sJQ2deMqm0ModWIoOBT82vAKK1uOhymnZ9QcdI1nQMYZkvh2hjFCHzV3iEgRQXHScZv3RA2WDPDlv1pcv(CRtbK4nrfKG0dQAw9DTFEXpEB2RAS0sqWOQyr4dHQdbRCSOoUn(pbgFnNqsrNGWuTzriAddPOpvvqnQxULUH4Ilttf9ac6ufpI6v5QJqN59r45vnL0BOCNkzAfLoBDkN9cBbPFr9sVFIkSfgMX491D9tYQxeCaU8ZnXDa5As9WORligewsmUHCwGPczWXh5qJRszu3sLbMIVVUFPy5ldzbaKuMgk2QQTUmAqayD)kXkaOwew0p1KQtHuuQYPPQ5p3O83CTsGZDg)zO6BOVrL13u39LL8f6TftivIDgcqu(TceJ(sBn7qtDWqtHWqtLWOdQBh6lChNveZJSZyX7OLhJG2Eoco3hKGo)Ke0SJsGWzjGOpPkUrnlvxJQThVHkUh9cxNBHRx33h1ukmw3PQlBGvPhxvsyCEg7QsBaJCxZRgaNOYbqVUW5wxq1AcRZqBNhGzVIuRQsi1Ud6nbd1Bz4YYYqDxdev7Het1janLmb91qaJfraZ6fTv4VTY(9c)xyc)QwTS64wSULBKxv9g5)R0EQrvh5SX0ne69k(xuk(FOUlATAVETwoJEQ6E91MKEPMZTutD)sczngN8ImslD87Kp811JuMA5gpq1RvCzPvi(LRuPvWuMte(ujmlPRHcCIC0Y8(4kCs9lXjnUgNiN(SBp7(WbUafHR7hyu5Xqu1xzRxo4Isoq133v(wNv(o88ewKu6fio3ceQpg1Mkvk)HUwP0liEofe1VF))G6Z8WBNQOsVaZxebgDhXGpu3JpR8JyqZlel14qcOFrhpjLILEjZZPKjwUtvQSq(HarDLAPPLQLZBTAPOF6SxSweRwlDt5APxp5CRNO6JtP(y0ySqeiSb0)Iuox6fKoZcsFu1PUt2zhYOie)yPuSjSCykEkvzjFfdyTuysaUVYpBtJZu(8MI7vIUCvIuDWlLF()6vJEfQrTOWWyQYWC(knmg7k71m7yntLP(e1h3YIbJtsLJPxD2GxXELTlwLnvhdEJNT56n6RsptQ66HZw9LPxo78kNLq(uRz53Hf9LsMArJ(sjtFPKjSVuY0xkz6lLmPV9kLm5pQ(0HO4chbAIy)gw7tX55EQDECsIHqJ6w2ymK80BcrjUMHoOTHrlM)TOh989oUC43egHaD8mp3l(F)]]
)
