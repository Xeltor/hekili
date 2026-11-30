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
local function stealthContext()
    return not Facade.InCombatLockdown()
        and plain(Facade.UnitAffectingCombat("player")) == false
        and hostileTarget()
        and plain(Facade.UnitIsPlayer("target")) == false
        and plain(Facade.IsMounted()) == false
        and plain(Facade.UnitOnTaxi("player")) == false
        and plain(Facade.IsStealthed()) == false
end

local function readyStealthCue()
    if not stealthContext() or (state.rogue_planned_pull and not state.settings.start_in_stealth) then
        return
    end
    local rank = Facade.KnownRank(STEALTH)
    if rank > 0 and plain(IsSpellUsable(STEALTH[rank])) == true then
        local cd = Facade.C_Spell.GetSpellCooldown(STEALTH[rank])
        if cd and plain(cd.isEnabled) ~= false and plain(cd.duration) == 0 then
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

spec:RegisterStateExpr("rogue_stealth_context", stealthContext)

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
        reapplies = true, -- L451: it comes back on its own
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
        removeBuff("stealth")
        removeBuff("vanish")
    end
end)

-- Riposte's window (L138; the Forever client answers Riposte as usable only inside the 5 s a parry opens): the client's
-- usability flip is the evaluator, its false->true edge opens the window, the flip back (Riposte cast, or the 5 s)
-- closes it. The belief owns the span, so it forecasts and survives a rebuild; a yes held past the 5 s (a second parry
-- the client counts) opens it again, unless our cast spent it (`reopen`, L138). (Runs in the belief's `now` context.)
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
    reopen = true,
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
        cooldownAfter = "cold_blood", -- cooldown on event (attribute 0x02000000): it starts when the aura ends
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

        -- the belief books the +2 at the cast (it opens no ticket: a builder's point fact must not read them as its own)
        now = function()
            gain(2, "combo_points")
        end,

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
        cooldownAfter = "stealth", -- cooldown on event (attribute 0x02000000): it starts when the aura ends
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

-- BEGIN generated settings: `make wowsims-settings` writes these lines from tools/wowsims/settings/rogue.lua
-- (edit that file, not these lines; tests/Forever/settings_generated_spec.lua)
local SETTINGS_SECTIONS = {
    rotation = { name = L["Rotation"], desc = L["Which abilities the priority recommends."] },
}
spec:RegisterSetting("use_backstab", false, {
    type = "toggle",
    name = L["Use Backstab"],
    desc = L["Builds combo points with Backstab, keeps Hemorrhage on the target and spends 4 combo points on Eviscerate, for a dagger in your main hand."],
    width = "full",
    section = SETTINGS_SECTIONS.rotation,
    spell = "backstab",
}, "combat", "assassination", "subtlety")
spec:RegisterSetting("use_expose_armor", false, {
    type = "toggle",
    name = L["Use Expose Armor"],
    desc = L["Keeps Expose Armor on the target and holds your other finishers while it needs refreshing, for when your raid assigns it to you."],
    width = "full",
    section = SETTINGS_SECTIONS.rotation,
    spell = "expose_armor",
}, "combat", "assassination", "subtlety")
spec:RegisterSetting("start_in_stealth", false, {
    type = "toggle",
    name = L["Start in Stealth"],
    desc = L["Recommends Stealth before the pull."],
    width = "full",
    section = SETTINGS_SECTIONS.rotation,
    spell = "stealth",
}, "combat", "assassination", "subtlety")
spec:RegisterSetting("use_ambush_opener", false, {
    type = "toggle",
    name = L["Use Ambush Opener"],
    desc = L["Opens the fight with Ambush from Stealth, and uses Vanish to set up another Ambush. Does nothing with Use Vanish for Damage off."],
    width = "full",
    section = SETTINGS_SECTIONS.rotation,
    spell = "ambush",
    advanced = true,
}, "combat", "assassination", "subtlety")
spec:RegisterSetting("use_vanish_for_damage", true, {
    type = "toggle",
    name = L["Use Vanish for Damage"],
    desc = L["Recommends Vanish during the fight for its damage, then Garrote from the stealth it gives. Off: neither."],
    width = "full",
    section = SETTINGS_SECTIONS.rotation,
    spell = "vanish",
    advanced = true,
}, "combat", "assassination", "subtlety")
spec:RegisterSetting("prio_slice_and_dice", false, {
    type = "toggle",
    name = L["Prioritise Slice and Dice"],
    desc = L["Refreshes Slice and Dice before your damage finishers."],
    width = "full",
    section = SETTINGS_SECTIONS.rotation,
    spell = "slice_and_dice",
    advanced = true,
}, "combat", "assassination", "subtlety")
-- END generated settings

-- The hand-built lists this file shipped before the wowsims.com packs: a saved choice of one falls back to the spec's
-- default.
spec:RetirePacks({ "Combat", "Assassination", "Subtlety" })

-- The three priorities, written by `make packs` (tools/make_pack.lua) from APLs/packs.lua and APLs/*.simc; edit those
-- and run it, never these blocks (tests/Forever/rogue_spec.lua checks they match). Pick one with
-- /hekili priority <name>.
spec:RegisterPack(
    "Combat (wowsims.com)",
    20261130001,
    [[Hekili:S3tAVnoow(BXFXTmMgj2jovxtJYby3zV6bZutJj9UZ3SIIfTT2iBzijN0zHr(TVpEijsk(OoISl7AeAGQDeLEx8DXZ38jZ)T5p47LsM)1BgFZNMm52XJhpz(dPVTJm)HDElE2Bf8JTEBG)9pfT5jV03F051Oxtc2KC1IOnJOV1BHrE(ui90(GW0Fz78Nmc0KDKfZF4V)3(p)V)3)5fmyn)H1b((e(hqswGGJF(9htxtE)rXZUEzum5fs87p6tw6TpeE9)LF9V8(JWJF)XCaSp4AkctUooA1EY1(7sU2BxyY1IV5k4pU6)njA7OFeGES32KqGI9HFhrXwqY7p657hT9hGF8m5TKRE)X)nVuVF2av48x)LFdaY600Dj)81xVkiD9(NOe(1AV6iaMaP5904LJhtMUCXNVfa7FbAkmy7Q3FCxCquCqAajHYmHHrVky8)r0)49h)pYW3Q9b(SxjoAdTTxxt8ac3Bl8p)YI3E)X)hsW2eXd2Nqea5VtLdu2b42GTuwfKpHHju(3lKSnn7tEL4TlAlLJ)n63LSpjv8bWhc)RV3gqRiNCFlJyteiAxWw2Bdu9da3)(Ju1cFaC)AuaiWbWq2eS1NeNHqI3I1G8d(nL82ftwsIjBxqOp7fo5ha8D0RBfCbquK0uqMrjYhiHKfPmbO37pgg8c8ZFKkPtPQVpfcV9x)1)e857bzF0Y3FCHqfzHhaVfuO5rPjpFGtEiL4fMcudLoHhZ1pbspoyJx8BxbQ7XrldcbZbpaPuXeqVCiolH)X)iiZDJwU0D1c)zt(XGLZeTpE4aXRq8VYlmCit10faWoVyIROT3)ZLG8Fy21Vgeg6Mg5MSp(LGxiuOY)ApGJjMbCs6EwpboaJw6cFJlOFM49mzBTGA2l7UiABACuOzWdwZE7a4eNgKKwl4Uj6fYgqnmdUdFA)YLxPaNR8P6agXxsA0wcqABQaxomO6hW09PAhU7yALxTF3Hsnb)M4LqG2gXPMCSyJswdQEKy3f7JtQQFQegzFeGpb6KbLfug7TlW3nMSISLe7rBxthKIIqV3CFIa2PZ(04cYcmcCPqc8SWXzzyzdXGvJBi5nxWbgrdlFMHL0OvRcbAhSP3MasGKHi4LIUvb)FGGbhDGBTupqdH3LPXJGaKeo7VcUQE)X)lWxIkpY)KHBGMDPEAUkbW19J54o)PUGBh4)Zv0YmpzFPl9DMnXmD5dIHW3(2rw30wY6VTCPfQI(2LiQShAHMGxbJKQrpyNrtoLiQjhktNdZdLKdfEZZ(bV9Pr)WiZmYtHE(GVWW9XXVvqO5XkZeiHEupWU72dg7de(pdiHi(KHFVH4hKAYeURWbAqQbcpCSMPUGYfma(ItDbDrrJMqCweh2lWCHt(90mYblcxxhXSJItEuIoEAIj(Tos4jl(3joQ3jjwx98pECdLmrMAQoaYXLyUPzetNf5Ws0S61h1zusxhddi)1mdqM9Bz)U8gV65TuKl(JDls)YSCmi95URl5(L(e41a0Boew9GFbemGIfGJdx(FcMIGJu6StmJQVqdl6s(9DrC)oo5WKsg8Ndon3efpK)5xj)mbnnWutGXo17K)OH6HGfb4whf67gTJSLs5gIk5T5P9jRltuV4TniznnOHlFu1dvAM)zmadUoOXeJODSWq1VcCjcJro9l3vMMkm689wTc(q(l8eznmQBzQ65GfpZOjE0wqtuOA9cXfc5VIKkEaz7kG2Ys4ydmGBI438rzdo3bVGWlq)YSPfasya8DhVFxAMg7l7eC5OH(eMs)cVek3sD4Rfzq7fE5MzJvjD)TGR4K1rPNnCGuYeuTLsXBZuTwa607yKoxN7qgOkEo12phfs8QWPqgKODGcySicubHFWFgKhjOeKC)mnQu88dLLUtgzu)6EvxF4(ouJhEllE4afRD8UivbvTDNOIYPDeklsFsl9H7kYlvbIz56YFIV3wQjNP8CWtzI8IxIr3LCyYYM3k8tIcJkulwTokjfcvMKgh8mrOGWibTwyQz1IqQ2VT4tfoSZcCL7v6GmRmGrVYm0iuRLUMzu7vri)czp1KhgUrcmEcCl6JlnY18u1SRRIXGUsZyjbClGyb0opTCsZ4WEwhSAnm0liJ7uD)SLYkpaItNQ7nAz0I9jCnxBkIzbDfrXHUzsmWpuxO6ewgBpAil593Ukm6(zcPQGgUAb8VMJ6ZHFwccCbXqhJb0NEW0JNnD4a(S0FvW2G0ayikVqGXrislXAiFSEkHTOq9zFmlOLtgw2SlggWIVihKmuXvwGWiWWCHU2Ke6icvYolpigkFBMTlf(S5XlLIlweXu5t0dLcFdvl8axUCvqIqcXI5awGKyPi)mDzfMDLxCCeO8jPUDS7Pv7T4)LGmYmve)zjtLZe1rzs6jaXGD5tntx5U6JaYlbjlOJON0iuC)SPYqzZ(0GqBWq4St8AiuTAInGfu8AW5tJOlvGKaY(e68JWDA)bGeDuII3gDAhztci)Du6cdJI8DxUp(nRPV0cxTzVBW2fE78wqNwuiSHJIfWbPWmqOhYMacK17nhYJRNLHwW29r7tC5WwXj(uXaWlyKswopraVDXptxyXlCEmNrkNdA4(TKeye1RwNEHZLYSsz(esK7zVluo8pMXHmMOeVHgpQ1SLcdm0qMIUBHX(um6xlHI6WamgIQ1DSSnM0EEwhhgmbW3ZDaFjCJtHgae68orIvDKBAfT(GOtxzxPNZhee0X3dqujXKwJtHLY6GVm7UXfPdMegSag(XwaMWpKh1Jwl0v3WbXkvXsyuv5y0AwWC2i3MNYoTFJgAxKjFZ5XSPgAYHbySAfoKu1ovGEhAgQ57ST06qlYGVmBsDM0l6eac(B7qEt1R6aK(2m)dld9ELoulxYVtwSN1Bl8tK5MvqHAZoyTvjOQ9g9rPKJ4c6CCZssQZdEAg5fCsHfMGlkpgCPxHom8o3a1OV9z3H5BptDvmIGdozluqEE)zRbr2qG0w)H8hNT2dve7rORSB)2fGQavl61O9B9tYdPm6OeurFPSKdYehfTPgJ9qnuBhqtMrjECDvRgXmYjBUK9Ostkw5Xf2gI2aTQQ9u1ah7iKoahRLhN(XbNd)wBMuRHxFY49boNwUVQj3YzGLLNSIf2etiOnsbASiHtKMUiRCCwo4KtX0Flqc322eQrE1YXBYANfSz4rqU408445P1CZOcSsxmtx1xC0W0GnK7PR5NMOUzItXudJjIenZLqFhkG47cn(gpIzCiiholKPKLVWSIhZ2O5wHRTzulhjYJwtGkh0MYMGlPNdk7TNiSrf58RsBcUo)ZYNQn2hvbLOoUuhheOme6qE5QjspF0bjkv7L7EMyKK7JMctB8VLjFS5Mag8VAxy3fyy0qSUbJ5K64KTkupffL6(82GLGTl049qc3yTmfTLBrB5gdTKVigg97aJep3r3xM95XunSZbIvLOkhcvppDlHubL4mlmX0mkmygy4PfA1INk0NlIrOojpAUQm2k3BLEtGA1bZ0LvyLtF6nNnpi6maDu5u4nAufu5s60l7MfsPk8mAec5R(S8DA2bLz9DufZBMJu)FRN5R8(x5PpxlHZQCC3R8CMR8uV46Mf8witE)gIwYq0OWYbfZBHdTcWzqF0bxxvsPsUTCG2gtJE18ln1Ct(i768g7nsunsOFyhjCod4MEt(lmtE7BGHIEpZIECLllkpaT)rv4BPwDlvQ71QV00QTfiZGxsrOm5wKcMz0TAVDXiESR6jjoY8BZi7EZ5lmZ5Qcs1wLiXX9zYKP96exC6eSx1G2GjWBS)5i39019eDDhrVg)fMgp9(1knK4MsmP27ipBMtUlFFq5t8sx7UXl(58592mbj953Ch8ok)DrhRe849PI1dw658GSM3xN3cb9pcNWyhJTlu6CSawb1R0KIkx5VX0NuS34(0i0UC(NXFsFIixIMGvCvZGT4x9DZxwDZf(YW6vVF20MSHB67XpZ7XnSBLlwoD28htpBX0RvN8Z0PO1InEM9fbNUD0hOTZJPxGdoItrjDVZqVcM8diFz2Ngr3PohJ4KhfGEEf8Dun2d4nA7Y1B9EMB9IFCkCSUH2gBoj17Nn5G9n62ahvET3G9dzW2Ni8LMfNTJ1cYH(4iV3tlunA(XEP32T92UdTTOd8BhtLg6xL4lqZD1ZcMdsuZ7oy20FAUal7uBK1NOyFKDUm62dVctkGLqU5CV79h8r8hGpXJaTkAlHetvMOHq88j5NKMCCNnajf0M9WmZOz3YC)0Oe5nPimy20SlzGSdEiMErVFQZB)uLpvKMNfAP5Zw9ilPD4MYvUNAiOv)igVCvuupqOoNKar5UCLMYO97qoPw9QBFpPUjFsGD4jfJCxPCA0erDkEmhI2HkaEH4ZX8RrhR2FqNLzdGB0XDWLJomODtuKSkXpD3)uS0NJq86y0ssBfrn)sdm7WcX1s785PsQ29ewLFJVmd3bLXj7Q3Z(LRND5lZc8CnpMoN6u3Q5dqV3TAVB1lC3QQJPV3l7fSxwTHRnOpl565oxAKM9o07DOFr5qFyENIYu0PFjPMpBWFg0(etVS21Yprm7Ykkz95H)Dvecdx7y5IB1vDk3pHKZrrd9HvQxyfnHDFSL(ylxwXw699)DUV)M09I5p2y0JdibpgvJlMYE9OZy9iw91KQTicjmt2bRTT12rkGI5idhQ27)7)55p8cjME37o)R3m(MpnzYTJhpEY8hO19XK5)28h0yv4rFDc95IeLN)VMvN(HhjHO5pSioaSZc8M)W5H0OgIJ5PW)9GpzP3(WutCQ0(xK2yoNlCpiZ0uEU21xzaTF9gePQw9wwghCy5vzDxMc(BTbET6WCJWHE9yMISPyAiY1v5gHL6wNMPy)oeSNxEaRjMTv)MBCbCMsyFcJWKRcZ1K4kH)fvuyNPeWpPra(YLbpG(gxg51TqoJBCu(dOKYNTtkFESeais1fAzkSLLdAk6)JAO3eBVRtkXYuNP0sw88hkkLZ4cRaLsFmLsNm(KrQ30isvPCrZOuD3LwOu9RltgHM9WQQv05KzEvGUjuPUJ2UHknvhPBtHKUj8MbLfD38yFQuDMvwcuDviTC1PMHxDp(2WBqE9MT5OoqVWvZWUUhFPCpocPy0GbmuW46fvBEkwU0sRD5KSO8ewWc(v7nopE6R41mYvp0sg5sVU(lLmyNuEtrkK01QssRfmv7fO1cBgtPhKQGPYRYLNF8MuQFucVuwnzA3LQ6NDszYUyWO1Qoz3OcLnRprpYTwId3QKdt7Qw11ZTjnND9yZAeZ0JoXi5lLsp6rG1tW7UkYg2ar1YQVnJC0d1IXjI6)s5yXvx)LRr5xgV(lZiY6gY0arwDmRQkA3DBv7UcovpiTQ2XdQ0A5oJ2xPUTqxvkUPeUE8DdQ1yMz1vpQo1X7pkBGfsNv6VRWmSDXrAFjaNrW6b1Lc1ztrUHvUN6u1VbHe9KAZeTOd0K)(mkhlYD5SN40ynlvZhqo0ATUwnJ1d3QshUXAhotCOh0mpR08q9vksmlrkLTrlsVqknc9QkEvLvCB1v8sfwC20Gv1OPpIkcQDM8)Ys5CTOxs8ujBakNGnnSNBQ4mIfB2nZwr8kjxKvEPAmJnXNfNt1wH77NnLbESP6mBTDQe4cF42RS5muHnVMflBuLiZc0rNCs1vm7JGc9WjyoYLkw6LrxIuzsNbvDx9yqT4UDhjpZwe2k7DTwvQXkl1vvAvRrnuNja0DUJkaYRZrxYca1cSovamv3NoAUysxUaxWIGsvFDMqOURvfFroVazFdLMDgJx1852AgtHfgAi3)oO0S3IOTvKxWu9aEDM8WMeWEsUhfUplphfMhlCmR0N1HYcrSO1Y16DgbGfKwUUV150HUDfJsqNaz1nhrhsmcJ1AvD4BC5HxR(WZyrSjD2wUDTM7mNfyllC8vu54XlD8v5XKly0ZjQZec6(1Bnzo0IaWszJxYIw5t1Cdu1Y72A(xnMWaK((QVubBrHLVHvwEP5fHJdvr0D1nPPIRVRoumAMKL2EB6xmx14M5IXvO7nPo0JawLQhlAMEPQ)SOw1ZKwyJkVRJwQVo6YrpTue7z0i243vtePdjwZ0cE2pQMUQv3EdL3Egt18znOnSJbUqvvKrlTzAf6iQzGbYblTf8zk64qmg2uUNwJuM0aldNkNvMtMq5Kxc9zYf8eCo)kH(vmGT7Q783WPxfETy9QuUAQAsL33qK1V1LE)p2P)bT0Ytf2FQUP9ytyRuw(ni)(2wx(pMspS0RKQu)Q2IccvPI9x3s2pdJ1DleyE2DZjadLl(8JcqRlN)mcSUBFaec0kfMlNAsvY3ivILWb20s0OA5ATkMRDg)jFK1AmqnjB0taQzZFElmgne)GriOP(G2j1j4EeA1hNrvOPGOpibhhlfQFlvQFlLQFl1QFBfRFJEoNDRwr8NQ3EUqXQuw50l0hbLL0nA2zhRLhES2E6Xo1hFSo)8J1SdqM2jiJzpHU1uWNxw5cSv7Nz18()YfPumhaFWRF7ELRtTYvDhlrvzJG0XyHj4DSi6rdrZqqjEDxv81L07AE9k)ivWY7TfoX2c)K(q9QJJ2opT3EdPYgsSlSNosaDwWq9EgUS8mu79kdYggQQkzULI6U9QCELL58QTlARYFB197v(VWu(Xw0V6ew0G3wrGr5wKdnA0)CV1trOWr1wEC0z6gs69g(xwg(1DMQXJ61A9mXHaDYKP9AnxyAn19K9ZbMI(IjuBS)7O39119uvb5g3r1BvCzzvu31mkDDqsAiXnL4PTujstP7K7Suj0WOwPV)M7OVKYdk66LGOOxxS3aKAGho38U0(2dN(7bZ2DryEWYhv9L)fMCM)D8N0N2ZfOPQ(QQIzQcdKzdXNE(vcu3fdyRMyVEWfLEa26yx4hSQo97NnTj77REfIZBfcl7HW8TfaBM0Px2e0BtVIdAVOzPB2vIT9Ea9yImqBh)tVfICmx8q)EPMY(njm(OAC6lA023S3m(81m2(zC5NWpgqow3KKJnNlm9(J3(fipy5Qkc6TM)GwZ9PBFjAoA7W5956UfSnFYZWUnPpYBl6c1RwC006Db8rCbm06QYWlrUkT0VK8xwUnOofA2b30bj(8DaLGDkmfuJwnA4WjPq(WeryJmW8Ga6DA8XCAGpJQa1kAlHet1SOrz88jjfJVld5zdwtbVzpmZqB2TmNunAifM0fgq3z58pQ4ScJPC07o7S2Dg2MSa)ulJxrGf4v7y7PDc)Y1)NEmRyr9ksNAfjSJ)U5tNTZjjAwUxBP5)A)oKZRyV243rAJOhJqdhoFhEM5ixyuNgfvuFQh1blEOQkOyZkHI5CDnRDIFmIF0blvpXkkFIA1pX)jzHJhH5EYO5M26jJ8wyfrreFqT0)Og5wHBZQCX8TRqkwjJ2hiOJdeGDPXy6cSbpZ2JQJSo2lC(8g07fU3l83tEHvNXHENYxUoLXU)iqgR4zEnm)J5aTJ9(lns3E))9()VC9)pmVVrz(e1V0QZNB7pt1eftxUwLVHKnB5k6B955)9uiLwC)dM3zOUsB5ou0lh6d7Jdv)4qAY9(GrN1bJ()BVRMLAqyGWpl9IT9g1tEHRoEr9G3lYiHwMM2WqO4Oh6ZU7UjKMcjqOJhCC6nfi7(vY(heY(5i6(TKr3ELq)ptv4RVwnARQnSzFFHVDMSXSNP7MSzzaD02B2z)HTZQPnQJQzDdgCVeAR8W0lEVClEKwhh5MFevT0uMPj(cM4(wu)pl4C8JZqESQPOjug8xB8JmNNQ)p6BPEjXlYtGrIThwz6o2HjPJ2br8WqLGJkZ3k5XKFKwIz1QjsQEcAzVOHThCkB1IoTMT8mK2JVxFStsPDanR(mUb7LsgNJsddqiblPJL6AESph83SuPQz4PkiQhL16Lf02s7aKeiWJm0j4E6NgmU4NkLBlsda6wWDwhQonQVYrcRhDjAGsEjjxLwwKbhAd69qEYAcf0NZr)bqr0hgkpezjaiOxcN9vc6ZBJWAXMnC4xhlNDqc3JK35bZKJEX3WTU27eJXHhw80)5k)TjQFZrVKP(1U3ks5hVM4vgs3)z4FVcw3FmsL83dQ3pjOMbtlWZRBH0UHlhaPDB5OeqBp4a4eUely(AE(0r5yu611HYf9G5kdjHAb9ZplKrmQthphjMW5lNYVnhgl(cZpmdr1991dEIyEJKYJi5fRJZJ98FshH20g8UNxVgLg6EI3rQ4z6WX0jWiKM5ajr3JG3rBDGoqsBMu6cmew(mF5XPIiGPYTIQ1V9eBxbV407lEuuXGOrQAmw)Zp]]
)
spec:RegisterPack(
    "Assassination (wowsims.com)",
    20261130001,
    [[Hekili:S3vFVnoUr)pl(F8jJUWXoXz3ThwhG(8AVdx3EO5EE6)zfflAB1ilzijNCPWiF27qkkjskouVezV2BfoG9CeL4md5m)MHVolMU43wCVRtczXxVEY1FC60BMmzY0f3N86oYI735S8jN1WpcC2c)7Fko2jo2lWjXlm4ThSEj8LyVTXJxgUDe9LF1p0XLwHpU3Zp5Ncw8O26oEhz5I7)B)1)3)V)7F0rSkxC)gpxxs63rIxAMI)4BpKSH82d8ND1QWiYZKO3EWLSYzVFYBp8N(1F5ThGhd)sPE27DfLlIVkkC9EYvU7IVYzNF8v8pDm8hJ)hXHbJ(aqKiNGyFqmCHFhsjQx8Bp446gg8dWpEI8A843E4)YjX5h1Wmw)LF63GkztsYU4F8QRw7LSz)Ju()kLxDeuNap784KvtMqMTA5NVbQ2FbkY3ly9BpSlYlmYlXJetLjF)Wx4Y)Fp8V)2d)pz0B9Epx2RefULw2lBioaJ7ea)ZpT813E4)N4feZFW(ycVs(B02bQ4asRxavuH2hF)yQ874tcsY(Kxio7cdOs8Vr)U49Xj8pa(q4FDD2cAm5S7RzmBmNq78cyVnW13ds)Bpq1vCHQ7xd9IP9nrKTEbUKOmcsCwUbA)GFtzVDrKvKisWsc9zpNY(EGCh(saxkaMIKKaTzuM8EIpzzcRb05Th89Eg(5hOT0juv7h9H3(R)6)j857H2(WvV9a0Z8iTFyPduFlP1MdLNCCbj5(eIJFcWnu(eECQ2kW6rEBDIEDmydefUYZhmvCws10Ihd8BAnopo9J)a0MBhUAL96LUZN(bVvZ5Lpz4a(RqCh747pKPAAdvWoNiInVS3(5s18Fy(vV457BNeAhVp6zVNj0An9RDajMOVIJt2Z6jWRWWv2W3yd6NXoprcQvTM9Y2lddsIc91x9GTTZoOEIs8ItQv9Un8zYwqnmREh(4(vRglvpJDP6aAPxCsyabyTTvqllwT66X09PAh27yALJ3V7qPIGFtCIjqzJs5MCQyIt2aQEKi7L7JIRQFQefzFeqpo5eRkdKmYzNNRDeznjGeXaav0bPKW35v7hjGD68poPGTaJaBAnbilP0SCDzIWGvJTp5vBaaJOqLpZOss461(aVd20bXqlq8qe6sj3AV)j0WGtoawlXb0qs7YuKrObK4p)VaqvV9WFgWsKLX0pz4wOyBksZ4yGw3njL25p1gGDG)FQIwM5j7lTPVZ8P65lxOzW)1VDS11TLT(RRwzGROVDjMk7Hg4j4vWyPA0d2z8KvjMA6HY85WCxj51sAXZ)bN9jH)Wi9cYJ(oUawO)(OOxly0CFLzni(ouey7D7bJ9bC8tpIpcMm87TexVeDMWDfnqDsnGJWXkMcbL3Wa0lkXg0f5fQJWzECyVadcN87jzSdMhUU2Jzh5N8O4D804t8BTNWtM)VtSxVtIVU6HpECDLmvKBQ2bYXLzUUzmtN55WG3S61h1zCsx7ddy)nmdqM9BzC30ch)uaL48)y3YKVmpNccFU9MsWV0NaVgqE9UWQx9xudAiXsa4Wo9pbtraiLoZfZP6lu3I2KFFxykUJvEDszJ0NdGMBdJgM(5JfFgNNgORiWyNIo5oAOQlyUdUnH(U2H7ibuoxJxjNTpUpEtzM6zNaV4nuNg2PJQEOuXPFgRIbOdQpXqAhlmu9XaKimg5KVCBzEQWOZ1z9A4dtFHhjBGrDlYvp5T8jgpL6Tf0e5QwptSbx(Rjj8hqcwd8wwahBHbCt4)oDu2a4oGccVa9lZMwaiGba7oA)UKmn2N3XLYrdDjmL(LoXuPLc4R4zq5fE(65tKzD3aakoEtyYzJeiembvBPK)2mvRLGo9ogRNQZDiRQkEo12pNecYkhuiRMODG86yziOcc)i9zqCKGsq8DZv4s(ZpuU1D6iT6x3jd9HJDi7p8gM)Wbsw74DrYnu1gorMKZ6iswe(Ks4d3wexQunMfRB6tCDcOMC6IZbpKjYZoXAHltRtw08gR)4q)Wc1I1BcJtaxLXjrEpr4kimwqPeMAwTyKQXT5FkhWoZXvoQ0brrzaJFffOrOwlDTWi3RIW(fT9utEy4gXW4jWTOpU8yQMNSMDDvmg0vAgRiaSaIfq7qAtznTd7zJ36nWqVGiUtuXzlfvUh4NorfnAv4Y9XLmHY8XYDAd9QKiG9PiMQ8rUuYcv)1X(H3nN3gYP44LW)Q3hFA1NfoqQyp0sR77zh0945ZgoiDo5h7f4L4bdi5zcmQbEqigDWJ1VWT84kl7JyUOSYOY2DrWWtC5rCKrQuvdWPbmOwOJmoMo(pPyXYDzHk36f7solBU3rbVGf(hL(evhNW3q15oK2Um2lM3cX8Wa2BKib)8mnxjHDTtuuiOQvs5641tl3BL(xC2iZWG)NLmmotuhfzPhbcdUdESz6k3wFcqE2lEjD87KgrI7MptSw2UpXZ3uDWH24VgcxlhgdybfTbWEAeFjxjXqBFmD2qsHOFh1eDmH83gDsgzt5x67i1f6hg6AVAF0RgdwPniT831lyPZoNL0jbfCsyjzbCqWPc4OHS1JaX4E9HCV4zXJ5fSpCFSDADpseeFgF42fcsjlNhjaAx0t0Lr8cxgZfKYrC6VpGedJFE9MKlCPuuuklNqyBp5CHkH)XmjKjeLKnu)rTwSKeGHAIl0oagPtXyDn4kQdDWOXRw3jYMesZXzDCeWyGEp1bYfhgNwBqLqNLjsKmqUU1V6DsovLDPEoxOHGoAEOgLcmP10KBPSX7lZVDsr4GX(ElHbBea1j8dXX4OucDTmSqSsLSegvvmgTwe0hnYn5HSt73OU25rY3CzmBIGMEyaMOwbGKS2PuT3HMHkyNTLxhAOn4lZNwNP4IoDFaEBhkBYOQdq6BZWhw578cDOw2KFNSCpR3MJtKbZY5qL5cS2Qeu1ETyusXiUKoJ2SGK6CNN6jEHKuyHXLIYJbx4vOddVZnq1ITp)wmS9m1v(icoyLTSa5X9NTIdzdbsz1gYFC2knuHVhUUYU9blbvbQw0lH7dCJZDPm6O4urDHReDYefgUTgJ9q2vBhWt6jjUFDzRg(8VjAUK9Ostbw5Xf2gMwdVkR9u1ah7iIoaNQLhN(XHMdpYMj1A0ZNmrBGvNkCvn1uwdmSuIvSiKyYOsC(upjCiGMUGOP0SSRfRIPQMtKultDKg5vl7TiRCMRIHhH2fRM7fopOKRhvqv6cpAl)IJgM4TLChD95uAQBwZjFIDXAI4fN2c9Dydu6oglDtcXmo4StQiKPKLViQ8hZ2u4gRxtZhworehRfNuwOfLn9ucphu2BptyIlYLxPY4sD(NLprzSpQcorEuLwwi1YqOd55XtfE(OdcCQYl39cXib4JMwNMKFdtDyZnb0GVQnQolRS1X5XWWe7Nc8wb2pqH3bHSIvYm0sUbTKR1us(YaO12hglBoyZxM)5j0E5ZbMvMPk7gtnsxdU1afPmTC(e1XvAhO5PfAw8NY1PkWPLNMef4cTLMIyOweO8CqpFzSUY5p1IZMjbvbGoUwA9nAufC5k6e0ANbRxfDgncH9LFw(oZ6G08MoQIzEYsO)V1ZDuE)R4eqRetxvGN9kpN5kp1Z3Q(gEdSzA)gQ)om9hrht5LKwBfvNg9rlCDvbLkXYYR02yA0RMFPPMRdJSRJDR3ir2iH(HDuJZzG00BYFHzYBElau07PVPhx5YGYdW7Vxf(wQv3sL6ET6lnTAtoY0GsYDLjwIGZmTWQ92fJs9DvVwIJS82m2U3C(cZCUkNuTvjIF8yMoDwVoXfNob7v1OnOR612)CK7E66EIUUJOxJ)ctJNEFuL4tSti6u7TeNnZP3MVtICjojBS36e9u(8ERNHe(8RVfEhP)UOJvO(s7t5RjRWZtDYQFNrEd40)iCICT0woxPZYq1Y5EPIKu5k)n6(KIDx2hhH2LN(zPpPpqKlrtWkUAwWw8R(U5lRU5cSmSE17MpRjB6L(E8Z8ECn733ILtNn)X0ZIl9AOj)urYlTyVDzErWPBO7bk7Dx6fEGf)Cis3)k0RSixpYxM)Xr0DlZXWp5rPspVC(oQg7I6gTL16TEpZTEXpqcwg3uzt0hK6DZNEW8MnBGLSS2BW(Umy7de(sZIZ0bdb5ytCK3)NfQgn)GJ0B72EB3HMw0H0BtsPc6xL4lqZD5ttLfIxZBpO30FwEdw2bJiRprY(i7Op0Th)dwRawa56J9Uhp49GhGpXJaVYllMervMOUqCCj5hyTCANnajjYM9WmZO53WGFAuG86uegmF2b5ZTZbm9IECQZBCQYNRq9ZcTW8zlFSHuoGr5k3Z040QFeJxUkkYhPsRtIJOCixHPmA)oKtlvV623tQBINLwR0GIrUTronAIOGIhZHODOIkVO5Zs)RrhR2FqvKzdGB0XDWLJomODtuKOkXNU9Flw6ZriOoATKuwru9V0a9awiqlTdZtMvnJewfUXxMJdqPDYU6r2VCr2fVoiWJ18yco1PWQ5dqVhwThw9chwvEm99OSxWOSkdxBqFuY1doxyKM9a69a6xua6dZ7uKMIo1Rz08zd(ZG2hF6LvUg7j8zxwsjRpo8VR8qO5M9kV5wEvNYXjeah5f07wPEUvuAS79T07B5YY3sp2)35y)nP7fdpwR3JdiopgvJ7(XE9OZy9iw(OKQTWDjmxeG102A7i5qrVNHdvJ()2pV4(Njr0BV2fF96jx)XPtVzYKjtxCpnpjgV43wCVIOcp6RtPpNhO8I)JS8Ap8ibcT4(LrEGDMNZI7ppAnQrZXIe4)U3LSYzVFIojvy)lslmxY5WdIcnvMRD(igi7xVgPvvj)elsJ06YPY8umT6VXu1RK3IBenuZFXuIndtdrmpe3iQu38AmL63Iq980PxnPSP8DCJt4Xug7JymMywlUMmxj6VSIeHmLb(Kcd4kM24a(BszIx3eFmUXr5pGYkF2mR85jcvaripklYHTm9jtj)FuH86e7DDskjMcMstXVlUVi1hJ3y5jLQGPC60jNmw96gXQsPxzgNQcxAGtvVUmzmA2dRk3kNZM5zn5MWLQaTDdxQlVl3MeVCtKnnklQW8yFQqEzvSfO6S2z5S5mJUQi(MORxE(zT5K2tnrpZOUkIVqShhHqmAWagkeC1KqDAiw20urD5GSOYeMZI0RxBCz80NHOzSRQRLm2LEJ4xkyWojDGIK4LRvMxwXzQYlqZD0mHs1jvHqLNNip)KnHq)OmEPOAY0UlL3m7K0kDXGrRvELUrjwAwFIQNBLahUrkgM2LDNRhSjnMDvFZkmZSJoZiGLs5hvpWQb4DBfrdRHPAz2QMXoQUAXKeEguPSV4QZxX1iDfJNVIzmzDDzQHjR2Nvvj56UnlxxHKQ6Kww74EzETCNr7ZS1g4RkBUPmUQ)DnQ1yMz1vpQo5963RyG5sNLQSRWmSD(rAFkZMXWQo11AE2WuHtnss2qlc9yzZAhrhvz67Zytm30LdvkLfRzMn(aYjuR1P2ySUZwLPT1MQTznhQEiZdbn3VELnj6BrkfArlILqiMb1KWDvzHBtPH7s5HB2CEv1qNpIkcYDMP)LHSFArVe)Pc2aujbBoxp3uXzml2uzMT83vYUilZs1ugBwolouQTI23nFgR6XMxZSfYPYkNdyBorGZif2KywSgrvsmd1o6mrkV8yVhsO67adixi3IxMCXczvCwTQc1JvRfxK7DOxl(7AmjoJLfNRktKwJuooRbqfChTbipXcDj3aiNpYPnaZuX0rd8s4Me4cUjOuYkN1iu3fMkDfnVafFnzYCMGx1K32AbtsegQjq)oitM3cVTvexWmvhEDw7HPwaZb5EuK(S4CKeEm3XS8Cwh2wW9fTrm1OZyamN0IjbUoNpuTRyCc6SflVti6qMHBSwRKPEJZM6kPtDMiIndZMITR1sN(OaBzEwVIeToEMwVkeZ0gg1yI6SgbvC9wZMdn0ayilRlyrl9PkWavTwUTw(L9jmaPVV6BqWwKh2ByIyxyErsPHCt0T1nOPI7QRoSzupllSx2uVfUQX1WftQq3isDiIawIDhZBMAMD)Si1UZATWgvEx7TuDrZf9EAiNVZ4rSXVlhishYS65f8OFKnDLtg8AYg8mHQ5ZAqBehnsHSQiJxAZ0k0rCZanSdwyl4Zu0XHz0SdC7uJuMWIfatLt6YjtM76moptSXdp58lJZxXWTUTUZ(sk)kjRflTK0Tivtsu9A8l(Tot1)(oOoOzIDAJ9hRBqlMASLYI9AA)(2Mg7pMTEybhjKy7LTf5mQucUVUz4EgfR7Q9RFUzZzanzx98DTFRZ(9mgSUR0pcdAKdZBNAssLxlxIfUa2Kk0O0UATY7QDM8jE6YACLQRTrn8LMn73TWyuJ)dgJyyRClhmTXuTVH0xVH8xVHeyFhKU9nNV9pPCSmNDcZ5(T8ev12Ju1P(mv15hQQMDQQuowvm7jSyJnm)LnkL8FgLt(7vUo1kxVVfnUQmpQPdyCAhlQhxmnmjpJDvgjxqVR5jX7Juw8U3w4uBlGT5Wmb025by2Biv2qIDl20rnqNfcupYWffYWNQ70TGTXAQk9EBitNBo1FxzU)UA7I2Q83wD)EL)lmLF09xBnClQbTL7yuSerxJAXN7TEkCfoQ2ThhDHUHSEVH)LLHFDN0ACVETwpJFYiNoDwVwZfMwtDxjH0ktsFrhP12)D07(66EQQQ5g3r1BvCzzvu3lbIKnEXj(e7eIJYsLimLUtV1q6bdJBf((RVL(sspOORxOg5968vHxOGu3563nZ3C40F5q2UBhYdg(OQVrSWANt)U0N0h2ZfOPADxivyGmBjU0Z5HN8(faB1e71dUO0dWwh7cCWQ60VB(SMSdR6vioVviWpY)fBKb2mPtVbgOxXCfhiDEXcx3Pet79a6XPyGYoJNE18yPpJA(9sIw9BIB8r14uk0OnkzVz85RzS5ZcYNmSFCnUDeNOpwy6LQU5BvDWYvUjO3A(DAn3hU9LO5OPdX2NQ7olx)j0c7kw(iVbKluVAXr4Qhc49abm04QYKM3yLkPFj5VSGnsyxcYn5aoAH4F(wGtWoTICUrjXfC4KKDBynryJmalT63dA8EanWNrvGB5LftIOAwuVmoUK4IX3Lr8SbRjr3ShMzOn)ggivJgsHoDHb0DwU8bxl)IaRKYrpC2znCg2MSa)09INMC50v5aYPCw6Y1)NDmtJp9ksNAfjSJYU(tXS1jXBwoQTW8FTFhYjdSxB87iTrSlTaDhIDR0iZrUyLonkQOyQh1blEOQ0kyZYRG5sDntOGVpMF0bdPuWkYPGkjvW)nzHJhHbpP1Ctz9KrElSmlicgulXhvy3kGnRcI5Bx2fSsbT3rqh7iOjx0l4r2EubY6yu485nOhfUhf(7juy5zCOhu(YfuUz34vwN5j273haAhJ(lms3E8)E8)lx8)H59nsZNO6L7C(CB)zQMiF6YvshmKSzlxsFRpo)VNCP0ISNqENH8kTLdOOMJWh27hQ((HuA37Dg17m6c2z03yxf)R27kx5eggi63cnbOdsvAOntAsAspoEccIgeipwgNjPiF7z3vhOiBjK9qrkOdST29zR9YhAF3svCntvm6E(AEZ(XcF3BYg3AMomzZ8mAnS3SZ(hBN1qluhDtTgm4Ejx6HX11B)7s8OSz1I(jnqDZdL5AxUGjES3f7NCHa)4muNQB5T5sR9gJFKH50DAXyVCns8YTfWiXgXQQCp74G0HDqeFfulfOYI9aCzQ3lRWSAneZnpaTCq2YoaoLwTysR5lph52e7jv0ltTMqZ6pJBWEPIjeO0WaekWs6uLPMh)9b)MvQ0ndpDbrD4X1en7sCfGuabEu5ob3r)0GXx(Pw5(I0bGWOOBc4)ZfDvoYI7OlrluYlj56Yk(gyt7qVhYt2q8EXCo6oakIEAO8Wcpbab9keSVkqFEFe2i3TtaNDSTSJk4AK6UiyMC05Fdx6SxjUexx4rE9NR83N96DBnbj7JhZQLoMO)z4VJGk6Ve5lE9G69dcQBGPf4(19qAy4YeinSLJsa1UXe4uIK))q42)UO8suF14q5SoWCPJmn9G(57fYjg9UxnfjWVPZhY5wpglr)gksYKsHpVEWteZBuuDcz0xtCES55t6i3LNE0186yuAUl02EsfpXeoM2bgH0nhOiAre8oS1b2dsSzsPdWXI3tILhNkIaMk)qwV(1Ny75c(pVn7rzndIgPRXy9Vd]]
)
spec:RegisterPack(
    "Subtlety (wowsims.com)",
    20261130001,
    [[Hekili:S31EVnoos(pl(F8iJDqIDItp9oODaUN7nl2T3bBM72)Zkkw026ISLHKCYKdg5Z(v8HKiPyr9iYUT7vya6XruISQIv9Rk(SMpz(Vn)bFVuY8VEZ4B(0Kj3oE84jZFi9TDK5pSZBXZERGFS1Bd8VpS)P0qs6BV)OZRrVMeSj5QfrBgrFV3cJ88P11t7dct)LTZFYy1MSJSy(d)9)2F6)()4Nte128hwh47t4FcjzbA78ZV)y6AY7pkE21lJIjVqIF)rFYsV9HPV)4)YV(xE)r4XV)OuvSp4AAZMCDC0Q9KR93LCT3UWKRfF1vWFC1)Bs02r)iu)XEBtcb62h(DeT9csE)rpF)OT)a8JNjVLC17p(V7L69ZgOdN)6V8BqLSonDxYpF91RcsxV)jkPFT2RocQtGC9EA8YXJjtxU4Z3cv7Fbkkmy7Q3FCxCquCqAajHYoHHrVky9)r0)49h)pZAVv7d8zVsC0gAzVUM4beU3w4F(LfaV))qc2MiEW(eIOs(7u5aLDaUnylLvb5tyycL)9cjBtZ(KxjE7I2s54FJ(Dj7tsfFa8HW)67Tb0oYj33Yi2erdTlyl7TbQ(bG7F)rQYHpuD)AuaiWHQHSjyRpjoRbjElwdYp43uYBxmzjjMSDbH(Sx4KFaW3rVUvWfarrstbzgLiFGeswKYeGEV)yyWlWp)rQKoLQg)ui82F9x)3GpFpi7Jw((JqpZt0(HfEq9TGwBEuAYZh4KhsjEHPa1qPt4XCDuG0Jd24f)2vGsFC0YGqWSWdAuQycOxEnolH)X)iiZDJwU0D1c)zt(XGLZeLpE4aXRq8VYlmCit10fQGDEXexrzV)NlvZ)Hzx)AqyOBAKBY(4xcEHqRv(x7bCmXCfNKUN1tGxHrlDHVXf0pt8EMSTw1A2l7UiABACuO5QhSO92b1tCAqsATQ3nrVq2aQHz17WN2VC5vk1Zv(uDaJTxsA0wcqABQOTCy1QFat3NQD4UJPvE1(Dhkve8BIxcbkBeNAYBfBuYAq1Je7UyFCsv9tLAr2hbTNO5KRklnzS3UaF3yYkYwsShTCnDqAte69M7teWoD2NgxqwGrGlTMaKfEBwUUS1WGvJBi5nxaaJO1kFM1kPrRwfc0oytVnbKajdrAxAZTk4)dem4nhaRL6bAi8UmnEeeGKWz)vaQ69h)VaSevEK)jd3af7srAUkbAR7hZB78N6cWoW)NROLzEY(sx67mBIz6YhedHV9TJSUPTK1FB5sluf9Tlruzp0cnbVcgjvJEWoJMCkrutouMohM7kjVw4fp7h82Ng9dJmZipf65dyHH7JJFRGqZ9vMjqc9OiWU72dg7de4NbKqemz43Bi(bPMmH7Q2a1j1abchRykeuUGbAV4uxqxuuOPgoZJd7fyq4KFpnJCW8W11Em7i)KhfVJNgFIFR9eEY8)DI96Ds81vp8XJRRKjYut1oqoUeZnnJy6mphw8MvV(OoJs6AFya5VMzaYSFlJ7Yl8QN3sBCXFSBr6xML3csFU76sWV0NaVg08MDHvV6VOgm0elaGdx(FcMIaqkDwkMr1xOUfDj)(UioUJtEDsjd(ZbqZnrXd5F(vYptqtdmveyStrN8hnu3fSWb36OqF3ODKTuk3GxjVnpTpzDzI6fVTbjRPonC5JQEOsX8pJvXa0b1NyeTJfgQ(vaKimg50VCxzAQWOZ3B1k4d5VWtK1WOULPQNdw8mJM4EBbnrHQ1lexWL)ksQ4bKTRaAllGJnWaUjIFZhLnaUdOGWlq)YSPfacyaWUJ3VlntJ9LDcUC0qFctPFHxcLBPa(AEg0EHxUz2yvs3FlafNSok9SHdKcMGQTuYFBMQ1cqNEhJ056ChYQQINtT9ZBcjEvakKvt0oqrDSicubHFWFgehjOeKC)mnQu88dLLUtgzu)6EvOpCSdv)H3Y8hoqXAhVlsvqvB4e1MCAh1KfHpPf(WDfXLQuJzX6YFIV3wQjNP4CWdzI8IxIr4sEDYIM3A9NefgvOwSADusk4Qmjno4zIqbHrcALWuZQfHunUT4tfa2zoUYrLoiZkdy0Rmdnc1APRzg1EveYVq2tn5HHBKaJNa3I(4sJCnpvn76QymOR0mwsaybelG2H0YjnJd7zDWQ1WqVGiUt1XzlfvEa4NovhnAz0I9jLmHY8XkCAd9QKyG8PiM60roxYcv)TRcJUFMqgkAXRwa)RmLuRbVNfJaxwy2LUkKRi0HsCKwn5ySQMEW0JNnD4a(u(FvW2G0aGIFHadkreJtTJFOWHvZyWPLCv2CFJs(al8oQ8j6UnHVHQXj5kNPCQOLVYlooc0MoHsBH17(yMGG)xcYit3x8NL09FcifaE9PMj9VR(DWKxcswqhpmPrnX9ZMkxlB2NgeARoeqfIxdHQvdlaIkpEnyl3i6sTssGEJe6SlWH8(a1eDmwI3gDs7ytHg)Du6cdJI8DxUp(nRo)BdYL4Dd2UWBN3ckUea66OOUDqcKgaUjBciqmJ3Ci3Ryw8nbB3hTpXLx3JKbfNkg(AbJuwnLedK7Z0LL7cNhZzKYrWfUFljbgp6Q1Px4CPmRuMpHWGE27cLd)JzCiJjkXBOG)TMTuX2neNL7wyKdfJD0cUFh6YPorx0Aw2gtA1VZrIbtG275oGVeW40AdQe6S2qIvbYnTEqFWMtxzxPNZhee0rhd1OyUL(GTPWszDWxMD34IaSscdwabVVfQt4hYJzqRe6Ad4GyLQyjmQQymAnlyoAKBZhUeTFJ6AxmILMZJztSYKddWy1kaKuyE6ClbGrDO9NkKZaegxW2fXrLn7NcJQLHEVgcd61L87Kf7zVRW4kdBsq5CSjJMOkHi5ddLBT7gV4UZwSkEuqOfTCDPv1U8oSVrZHwBvGgArX8lZMuN5XBbD(QzHS15UYnlFlm1kS3fMzLhHT0RqhKDNdxy0tZS7W804K1rLnaLSj9p36z0bNsplZglBqAARVq(JZwBHk8okmm3TF7cWUJQM)A0(T(j5o9gDuC7PVuv8pL7gmokAtngDKAWaDanzUjXJ8qDoZfZ4MmgF2JknPxMgNzBiB7cOYJpUBAd9Xvxsf1(Cj0reXGQOItSHsTMcGtgVpW50Y9vnBxodSSaKvS0LycbTrZqdtuaJ00LrL3MLDz5umb3IgHBDBQPrE1YEHYkN5cA4rqU406Wp)YSBgv0Q0LR0v9fhnmnyd5E6Q6PjQBM4KZNOIirXCj03Hci((mJpH(mJdb5WzHmLS8LEv8y2wj3A9ABw)YBe5rukAkh0IYMeoPNdk7TNiSrf58RszcUo)ZYNoq2hvbLOo2zhhKAzi0H8YvtKEonYlSxU7zIrsWhnToTX)wMG0MBcyaF1yKHooocVfpffL6(82GLG9du49qOWyLmfTKBrl5gdLKV8hgT9HrSNd28LzFEmTx(CGyvjQYUX0Jw2IBnqrktlxmDKcL2bgEAHML4PcDQcCA1jdsdUWyPCed9IaLNdMPlR1vo9PxC28LOZa0XatRVrJQGkxsNgA3my9QANrJqiF1NLVFUoOm7WJQy(1CK6)B9mKL3)kpn7Ab9vf4zVYZzUYt98TAwWBHm59BO(7W0FKDmLxcV2kQod6Jo46QskvYLLxPTX0Oxn)stn3egzxh7wVrIQrc9d7iHZza30BYFHzYBFJou07zw0JRCzr5bO9pQcFl1QBPsDVw9LMwTnhzgqjfUYKlrYzMry1E7IrCFx1tsCK53Mr29MZxyMZv5KQTkrIdvZKjt71jU40jyVQbTbtvVX(NJC3tx3t01De9A8xyA80BXQ0qIBkXKAVJ8Szo5U8T(L0(LIiM3BZeK0NFZDW7O83fDSs1hVpT8(YI7K18()8wWP)r4C86ySCHsNJLQvq9kfPOYv(Bm9jfBxRpncTlN)z8N0hiYLOjyfNjmSf)QVB(YQBwD3TAE)xoTjB6L(E8Z8ECdBC7ILtNn)X0tWl9YRjZlA26klTNRj2weC62wFG2MTMEnj4W3EZxr3)k0l6i)aYxM9Pr0DlZXWp5rPspVC(oQgB79gTL16TEpZTEX3H)ow3uzJnhK69ZMCW(MnBGJkV2BW(Hmy7de(sZIZ2bob54yCK3)NfQgn)aP0B72EB3H2w0b(DqPsb9Rs8fO5U6P0YbXR5DhmB6pnxGLDYjY6tuSpYoBeD7biHjfWci3CS394bFe8a8jEeOvrzjKyQYe1fINpj)0SK32zdqsPzZEyMz0SBzWpnkqEtkcdMn9G6b75aMErpo15nov5ZMO5zHwA(Svp2qAhWOCL7PgCA1pIXlxff1tcQZjXruoKR0ugTFhYPLQxD77j1n5tJRdpOyK7uLtJMikO4XCiAhQOYleFoMFn6y1(d6SmBaCJoUdUC0HbTBIIKvj(P7(NIL(CecQJrljTve18lnWmGfc0s7W8ujv7iHvHB8Lz4augNSREK9lxKD5l7b8ynpMGtDkSA(a07Hv7HvVWHvvhtFpk7fmkR2W1g0hLC9GZLgPzpGEpG(ffG(W8ofLPOt)YunF2G)mO9jMEzTl)EIy2LvuY6Jd)7kpegU6VYf3QR6uoor5BlZE3k1ZTIMWU33sVVLllFl9y)FNJ93KUxm8yJEpoG48yunUCi71JoJ1JyzXsQ2IWLWmzawBBRTJKdfZEgoun6)7)55p8cjMEd4o)R3m(MpnzYTJhpEY8hOzxXK5)28h0yv4rFDc95IaLN)VMLn8Hhj1qZFyrCayNf4n)HZdPrnehZtH)7bFYsV9HPM4uP9ViTWCoxapiZ0uEU2zXyOz)6nisvTSASCBWRlVkZUX0Q)wBvVw2oUrTHEwpM2ytX0qKZEXnQvQB2qM263H065jHVA2Y2YsYnonjtjSpHryY564AsCLA)fvK(KPeWpPra(YjBoG(gxUXRB6sg34O8hqjLpBNu(8yPkGiL9LLPWwM0LPn)FuR5nX276KezmfmLMyGN)qrctgxyfOKGHPu6KXNms9MgrQkjLzgLQdxAHs1VUmzeA2dRkJmNtM55A5MqL6aTDdvAkBn3M01Ct4ndkl6W8yFQu2CvwcuDU(SCoGM1U6i(2A3G8S6AZB6a90dnR11r8LI94ieIrdgWqbJRN6Q5Hy5stG1LdYIYtyol4xV2484PpVsZixDxlzKl9kZVuWGDssefjDnxR81SMZuTxGMXPzmLUtQcMkp)sE(XBsH(rj8sr1KPDxkFB2jjJ6IbJwRSrDJsh1S(eDp3AboCRsmmTlNqxpytAm76(M1iMPhDIrclLsp6EG1dW7UkIg2ar1YCCnJC0D1IXjISWszFXvNLJRrsogplhZiY66Y0arwTpRQsn2DBUXUcov3jTQ2XdQ0A5oJ2NpSTqxvkUPeUU)DdQ1yMz1vpQozl7pkBG5sNLGTRWmSD(rAFI2MrW6o1nAE2WCLtnsT2GeHESSzYr0rvYFFgzQ7Mg7BuUswkZn1j5)YDcDtvdFSM5m6diNbUwNIUlhMyUKmL5B0ScyHh)kzfZCsPGoArugsrtONwVRkVExkXEZ42Qgo6rStsG0SVMz27IEcXt163WMBWS1tUsEdzDlQmS(BXM2WIt5zRA77NnLv9ytuy2kJuzLlqaTN)Wznf2ScwSOlv2ywQD0P2tD9M(inHoymgkNukjVCZLiLmYz1ADXolUz07q3aI31AUFgl5pxvUYSgzQCMaqhkhvaKNPEUKfaQPXCQayQUtb0izKoA(xWIGs54CMqOUR0dFjcVazFdjaDgJx1SH2Agt1fOHiN7GeGElCnxHR2P6o86m5HnjGv)WhhU3u8HtXChZsCyDOSq4lsjJQZiamN0YzvToNo0TRyuc60VQU1c6qIrySwRCWEJtc7AzHDglInLT2ITR1CN5OaBz6zVI8ZoEcAVketUGrpMOotiOIjoaH3fC(XndTlnsA(lRbfOhwu2BxCvDCYLlcMREz1DktCxvlDARjyDh0TwFBOfnzlj0DjOzLpvTt8U6gvtXv0vhkJm3ViTf20V8TQXTVfJRWgnCxIBHLN4X85wNef)zrMINjbXgvFx7NxF9Z5FALPqEgnIflIAiuDiXAMwWJBtDjWuZT8gsU8mMQntcrByiezkwqn4t3s3046tttj7ag1Hfpc(SC1ru3GQiVtSzktAGT2ZvoJsNmHYjpb2ZKl4t9(5xcSVIbB(P6o1lC6vHxlwPkLlLQMK37n4V9BDIV)JDUFqtS7mHDDdgYMWwjP4Bq(9TnR4FmLEybDjLN8vTffeQs(YVUjmFwlw31L38mtNtagsw75hcGwNm9zeyD3ZBieOvkmxo1KCuVrQSPtPsJYIR1knU2z8N8HvRXvQjzJE8qnBU)BHXOb)hmcbl0NsbKBnZ9BjB4BjD4BjF43bzVF7PV)tkfRszNWu4FlpGwT9eADQpIwD(z0QzhslTtPfZEcl4zlZEBJYW)NrP4)ELRtTYvTxX4k87J0XyHj4DSOECX0Wu8m2vj4Cj9UMNtWpsjf8EBHtSTWpHTJYSb025by2Biv2qIDP40rcOZcgQhz4YczOUt3c22kQQSfULeNU9mjELPs8QTlARYFB197v(VWu(XMTS64w0aARWXOCjYUgnIp3B9u4kCuTLhhDMUHKEVH)LLHFDN0ACVETwptCqlNmzAVwZfMwtDxjbELPOVyQPn2)D07(66EQQQ5g3r1BvCzzvOVYvywfPRdssdjUPepTLkrAkDNCNLSngg1k993Ch9LuEqrxVunk61lVxf5UZnVxUV9WP)UMSDx2KhS8rvFbBHjN5Fh)j9H9CbAQw3fsf9e4ITAI96bxu6byRJT5DnU5n380MSdR6vioVviWpkffBKb2mPtVqhO3yD53a7zRKV0XGGyBVhqpmjd0o)d0B6hhZjOZVxYBRFtCJpQgNfLgTrj7nJpFnJTFqH(jl7hxRBhXXMJfMEhTB)sAhSCvfb9wZFqR5(WTVenhTDYV(CD3z5Mp5xy3yZh5nGCH6vloAy9qaFeiGHwxvgEAOvPK(LK)Yc2GckGEXTB8Gt6G4F(oGsWofKcQrlpiC4KKSCyIiSrgGLL(7bn(iGg4ZOkqTIYsiXunlQxgpFssX47YA8SbRP0UzpmZqB2TmqQgnKct6cdO7SC1t2gDKMMvo6HZoRHZW2Kf4Nqy8SUROD1oGCANLUC9)PhZScuVI0Pwrc74WB(uz7Cs8MLJAln)x73HCYa71g)osBe7IpW0XG3HhzoY1k1Prrfft9OoyXdvLLcBwAkmNRRz(j8Jr8Joyjdfwrkkulhf(pjlC8im4jJMBARNmYBHLOcrWGAj(Og5wbSzvqmF7swHvYO9oc6yhbyNCBt3wl4r2EubY6yu485nOhfUhf(7juy1zCOhu(Yfug7k0czSIN55j8pgaAhJ(lns3E8)E8)lx8)H59nkZNO(vBD(CB)zQMOy6Y1YUmKSzlxrFRpo)VNCPGE5)GFt)L3zOUsB5akLV7G79dvB)qAY9ENr9oJUGDgP6Q4)V9UAwQbHbc)S0l22BTEYl9QJxup49ImsGY00cdbWrp4ZU7U5NgbcKW4bDMEtbYUFLS)bHSFxtv8VovXSBkS(n77k89GjBm7z6UjBw7rVJ9QD2Fy7SAAJ6iBm2Gb3t(2kpmD92FUfpIR3Tzyoiu28qzM2LlyI7Ar9FpNZXpodrtvBERVSKVY4hPLozNw01s9sIVincgj2iwfXhzNdsh6brn5)QcoQmxRKht8wCjMvRMic6a0YPIw2jWPuRfvAnB5zO2hxV(4bj(1r0S8Z4gSxkzCoknmaHaSKAkv18yFo4VzXczZWtwqupAH1jxPDG2birqGhHVtW90pnyCXpLk3wKga0TG7Ko0j6M(khjfE0LOfk5LKCvCzEcCOm07H8Kvm5NlNJ(dGIOpouUBJLaGGErC2hrOpVncRlYY4WVowk7SaUhjUXbMjh98pHBD67etXJLwCH)Lk)TjdFZrhHZ(XRz3wdX2)i8VZGz7NIlp(9G6Tbb1eyAbEEDlKofVtAH0UTCucO6docoHlXcMpNMgokNI4VMhkx1dMBnSZPf0V8SqgXip9ULi9fUCDi)2gWyXvy(X5rQUVVEWteZBev2GeeSkop2D9jD4BtBycwNnmL67EIFGuXluHJPtGrinZbcIuibVdDDGdGeDMu6cmKc(cx5XPIiGPYdfv7F5b2XCE(xVU6(IkgenswJX(V)d]]
)

-- (1.0.0 settings) each priority's stable id: the store keeps its setting values under it, so a renamed pack keeps
-- them. Hand-written, never changed.
spec:RegisterPackIDs({
    ["Combat (wowsims.com)"] = "rogue-combat-wowsims",
    ["Assassination (wowsims.com)"] = "rogue-assassination-wowsims",
    ["Subtlety (wowsims.com)"] = "rogue-subtlety-wowsims",
})
