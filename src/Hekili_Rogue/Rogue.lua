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
            settingsPage = true,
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
            settingsPage = true,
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
            settingsPage = true,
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

-- Bonescythe Armor (set 524; wowsims a4bb3482df assets/database/db.json) 4-piece Head Rush (28812, sim/rogue/item_sets.go):
-- a Backstab, Sinister Strike or Hemorrhage crit restores 5 energy. A crit is a chance (owner L1397, CHANCE): the belief's
-- `now` only may gain it, the sim's `handler` books nothing.
local BONESCYTHE = { 22476, 22477, 22478, 22479, 22480, 22481, 22482, 22483, 23060 }
local function headRush(set_bonus, mayGain)
    if mayGain and set_bonus.bonescythe_4pc > 0 then
        mayGain(5, "energy")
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
spec:RegisterGear("bonescythe", unpack(BONESCYTHE))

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
            headRush(set_bonus, mayGain)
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
            spend(combo_points.current, "combo_points") -- the spend fact: the points go only with a landing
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
            spend(combo_points.current, "combo_points") -- the spend fact: the points go only with a landing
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
            headRush(set_bonus, mayGain)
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
            spend(combo_points.current, "combo_points") -- the spend fact: the points go only with a landing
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
            headRush(set_bonus, mayGain)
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
            spend(combo_points.current, "combo_points") -- the spend fact: the points go only with a landing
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
-- (X4) the defensive racials' thresholds: every pack's low-health line (translator rule 13, Protection Warrior's 50%),
-- every spec, shown to that race alone (L1839 (b), the race its `known` reads)
for _, r in ipairs({ { "stoneform", "dwarf" }, { "shatter_curse", "orc" } }) do
    local option = spec:HealthOption(r[1])
    option.hidden = function()
        return state.race[r[2]] ~= true
    end
    spec:RegisterSetting(r[1] .. "_health", 50, option)
end

-- BEGIN generated settings: `make wowsims-settings` writes these lines from tools/wowsims/settings/rogue.lua
-- (edit that file, not these lines; tests/Forever/settings_generated_spec.lua)
local SETTINGS_SECTIONS = {
    rotation = { name = L["Rotation"], desc = L["Which abilities the priority recommends."] },
}
spec:RegisterSetting("use_backstab", false, {
    type = "toggle",
    name = L["Use {spell:53}"],
    desc = L["Builds combo points with {spell:53}, keeps {spell:16511} on the target and spends 4 combo points on {spell:2098}, for a dagger in your main hand."],
    width = "full",
    section = SETTINGS_SECTIONS.rotation,
    spell = "backstab",
}, "combat", "assassination", "subtlety")
spec:RegisterSetting("use_expose_armor", false, {
    type = "toggle",
    name = L["Use {spell:8647}"],
    desc = L["Keeps {spell:8647} on the target and holds your other finishers while it needs refreshing, for when your raid assigns it to you."],
    width = "full",
    section = SETTINGS_SECTIONS.rotation,
    spell = "expose_armor",
}, "combat", "assassination", "subtlety")
spec:RegisterSetting("start_in_stealth", false, {
    type = "toggle",
    name = L["Start in {spell:1784}"],
    desc = L["Recommends {spell:1784} before the pull."],
    width = "full",
    section = SETTINGS_SECTIONS.rotation,
    spell = "stealth",
}, "combat", "assassination", "subtlety")
spec:RegisterSetting("use_ambush_opener", false, {
    type = "toggle",
    name = L["Use {spell:8676} Opener"],
    desc = L["Opens the fight with {spell:8676} when you start in {spell:1784}. While on, {spell:1856} is not used for damage."],
    width = "full",
    section = SETTINGS_SECTIONS.rotation,
    spell = "ambush",
    advanced = true,
}, "combat", "assassination", "subtlety")
spec:RegisterSetting("use_vanish_for_damage", true, {
    type = "toggle",
    name = L["Use {spell:1856} for Damage"],
    desc = L["Recommends {spell:1856} during the fight for its damage, then {spell:8676} from the {spell:1784} it gives with {spell:14079}; without it, {spell:703} only if its effect is not already on the target. Off: neither."],
    width = "full",
    section = SETTINGS_SECTIONS.rotation,
    spell = "vanish",
    advanced = true,
}, "combat", "assassination", "subtlety")
spec:RegisterSetting("prio_slice_and_dice", false, {
    type = "toggle",
    name = L["Prioritise {spell:5171}"],
    desc = L["Refreshes {spell:5171} before your damage finishers."],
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
    20261204000,
    [[Hekili:S3ZAZnoUr(BrFrHSYwEKKLND2TSCv3L71MkzZwX7D5BMMwcYINPivrs5z9vQ8V9RXlsaq0Gu0uETMWKQMvgGOr3n6x4zF307(17UDvyb5UFE2KzFE6SjZNmzYD3w8YoYD3UlC5tHpc)ijCl8V)P0Tpew869EFn9R5rBZVyz6wF6x9sCA4kkKEyFuCXpLC3dwbA(oYY7U9V)3(p)V)3)XLmyD3TBIwTIWBajFjsF8JVEFXgYR3lk7tRtZiptYE9(vK1H7JHp)F5x(lVEpu8R3xcG9rFI2H5Fkl9X9KpTAx(Nc3fN)jrBUa(Jl(FZtt8)oa6zHj5XagVc(DkT3IYF9(WvRst(dWpEI8s(fVE))wyr4pAbl8(R)0VcaztrXU8F8tF6XOIn7FGI4FY4t9bycOw48hE4Y5Fz2Q1R)baS)fOQ4OKhF9(DzrPzrfrKCkXehN(vbH)ps)hVE))HS)ECF0k2NKLULw3x3qcbepmb(NFA5lVE))djkjxuW(CIai)DkFGsoa1gLqjvG)ehNtP)WyssHSjFLeUlnHsX)kTD57ZlenaAi8VRc3csfLO7lsKnx0r7IsyFnG13cu)R3tflwbG7xsJagoagY2OKvKmzhscxUb4FWVPO3UmYAsgjzjHw2ZC0pcO70VMiOcaPiffapJIK3sIjllymWWxVpo6z4NFhLtxqfFFig(6F(x(tqZ3d8(01VE)sHiYYqaElPqlKItHRak52csyCbGnu8ekMlFcOEw02WSxUae3ZsxhfdQdHqNszta(YH4ICEJ)oGNhKUEDWJlxTy63fTEHO(jJhj(eYQlcJJhZendaaSlmJeiQ71)Cni)hx8PVgfhhuKgKVp75ONjuOYBDiqXe7aoVypBKahGPRdG2eaYN5HprsAfuLFCWY0KIS0y7Gh0Md3bWjRikVOvWDB6ZKTGyOeUJFy)61xObNlwrLbS2F5fPjea122qF5XG6QiMSpv6iyhtQ8I97ouRk43KWCcuNphBk7fxyYgq0JKfSCFwEtJt16rwJG(t0DQGYrxMfUlAvqg5rscjlKwVHmiTlIdFj4bcONU4ZtQqlqjiGcjWYcVpRdlxDmO1eetEjamGrm6LVW6LI0hFmgWDqNojh4a5Jr6xA39y0)hWyW7oWSwriiHWhYmOrGbsIx8xbtvVE))fylrNg5nz8wO6aQLMlYH(6Mj8(US0aWSd8F5cAs1twldOFZIP2XRvaBi(LF)qRzDfT(BRx7aROFDnKswOdCc(emuQfJG9go5vdPMEOoEoU0vsju4vV4peUVi9p4BNqEioCfylmEFw2lviAPVsjdjoKAboy3EqzFKW(zejgXMm87TKvrf2uH7R(a1j1iHfow1utqLmgO)YkcazrrL26yPhh2hWmHt(Tcj6G5HRV9y2t(jpjEhFF8j(7TNW3n)FVZE9Ex811o7JNwxjtvXMMDGCArMzhhY0BEoC4nRDJr9gM03(WmTpSHBT)PeANj(JDllUEHIXFXNhSPMX2AQ6TaCQnXci5LW606EfAg8knhb4WNbmh7oyBh8RGGLUyjywlG)NGHcWmpDTtwqLMPoTdi)2UuoRYReMu0GxoysFBA2yEZVqTmbonYwvGPiQTZv(Jndqq4(DtA8QG0DKekMBXNz42h2NVHHuEE4E91qyEByqfSQvebe5e)d6e1ZHjrW3acpb81mymFHgUiAlml6NHqh4qbShYiGXEJeFWJBsZlaL98ISONiY6p4ji)hdZYslicMYkctbswiedfq95389(W)BmnqIuQ2qsr(fGqxga(RVQoRQYs1QWhFeij(h8aztuIwKbpfT8jgRIhIcO(k0hFMeaCShjfIcijpcKSmkTTKycr8B(staEebxhWhqBPCTua(nODKTFxHun)5DcMNVKqxgMt5XuVKgUtn(GNNTyIoQVkb8FLVjT4ddfOebgDmUwqksj(LGQ2ogQZh1pibvv5udMLDHcTkSKkHeDauaJLPGMb8dEzsbNfgyPO8d15UtTlFDJU)cCtA6brCjliIrAgHWhI0zuT2kNExoVN6YkFkgXCDvvW8AquobbEjRctOQC2coepotYZH5wTIZHjBkqoHFEACALyHHjhUac3WIEnmXSwHin7or0uHFeP3(sRshujLrm8vLG8r1w6BIrFufb9R49uvEyoA5WKWW1OpT4ixYtxYUTcgJ6ljJ1eWSaIgq3S0YrnRZvCt0JBG5RcttPW0oBTPYebHpuyAnAD6Y95CjxxcIsF5IGlGHzsgqputOMiMKS9hZMXZlxeNEZcbxvGdxSe(x7bJWHVmUfoJySNvh6ZpyR4fZhldOikjQicMx3ZLbt472Lp2iLqxui(SpJ50YZDCnCHfWnskeZBmOwqNgTwqJLoXqPB7KDn3NhV)sf)IvEm1AIPRuOnuPWdC(Yfr5coeZNdObsYu88ZKL1iwrCAQIBN6rA9rl(FjqdZOhnvv(GioQIspaDmOx(WXjRCv77aYZr5lPldc5O6IBwmxfkB3xef7cgcJDIpdbR1dSb0GY2agFok8shi5aVpNoduUr73aKOtTw81ORvlBou8VrBimonDvW69zV4m8LoyQv(Trjld3fUKUwY0jwPPbCqXnd46HSnIar9o7qPFDzeArj7t3NhWHTMr85IvTOIqQP58abS2L9eaWZDASKqQhdA8(esomr)h3uCMtLQKsD6ecK7PWZuk8hKuiJiQrBO(J6mzPraJTePyqcm3NQz)6Wvup6GXIxT(JKDrKUJZ60qG5q)9upqxcZ4uObaHUCwKmDd522gW3y3zkSRnYTcye053dqulWKo3NcnLnrxV4QjvHdMhhTeM(rcat4hQZ6XOg6wc5HOLQPj43umgDMeShnYLLHSth3OU2frYF80OCPHMEyegP2GbjDPtnO3JQHg2o7kUo2bp46ftBZIErxaqWEBpsB6wvhHm2kTpSoo8R0PAfq(nYY9SrB5QmlmZkWqJvhS1IeuXER2O0IrCjDP3zbj17opT35vusLgMGkQphCLpHon8Exb1QT9fxHzBxkUkMrWbp5(xug3VCRrKtbYyBrklwULin47riRSBFYsquGkf9109jRYlDP4FsCQyU)FQozYst32I5EO7QThWj7DjUFDDTgXkYPQUilQ2IIvFEHDbPTGR6spnnXXEQthH3R1NN(PPph)7TAsRME97gTpY79L6BAXT88gHVZPnUJPJCV0IO7W54rgZMG6VsyO5y3Fyowv3bMNx1AKRUJShS13iFADNsY6zEKg7G3nUbwhgJX74D2xg7Zm)QELUJNb6FOpBNWVzXu)dEU3)ae2bYEzVOCNknaM4d8v4Vcbem2RO6td3fI5(9H9wtwwvELF8a5NimUcOaH4uHuiTKNkkMDfa8ByFFgHpsO3ATZYzTgRxRzBRIASwdvQYSvQZfTw70Qu0YsHJRx8L6hjI2UELU6Fp0QKlFOs5GvIUJeUWcNmHYMvUqMSg1aMOpRFppeOmggNF(IPkL7Fqbtn(4(Ni8DlE4eMUOFhlT7XR9BXZKBMDF0d(JXggSgXp4Qt4i(H00IGNsIwdQ8qL3atNbRM5O1CjAnZSut5weHzZvvrMEkSg9raz1rQ6bFyolihbJacXsnmXI4kuygzP0kPArPM2jnwcndtvwRLBTYSkqS6GD8YjSkXpZQLE7nja6AEqHNVFdy5A6I3hi9M2u)47JG(6LvE8cpOTM6(nSQKEkJ)DEDflhFv3CcosIP(wxqBq45JTWt78RBNX7an5JBisjJr9cR6uSSgo0QaNf5rpCzvfHk16kbAxungeZp3eZTzJSVJBCqjrxjH2WEI58bGAgu5pZu5DF8qQg9SZ6XfUCi8OUWtDuGVJs1DuOEqQ(CtQ2LJmlwjfUYuRrXzMvZQd6f(CFxTJtCIP3JdThuNpZuNBYjvxfIe7CX0PZhKjo7KjyFQfPbBG364ZjE4PVhj67bIbj(ZmjE6t(wrmjOGytS3tD1mNEv5UYVIewSjyBy2tLR7TDesP5ZUc(gT)UAGvbE8XuX(bRuo3jR9tn7Lh8ofxRCpR1le68Cawb2RvLMix92yRjLBp80p7JoKZBgVKHarohvbB41pcBZVggMpVgMRSLHnQEZI5hZrvAye)d(iULZcE12PZw)y6n3M(SWuEJzf1wDS(CVj40d7)iJZ1n95XWtChvPhBi6Rc2QiY1l(Sp9qkDk8tEsa6hlNV(T4e2Fuh0WbT3p4AV4xwfpNNLVj2ds9Mftp4(m(nYtNwhuyFtkSdbcFUPX56sd5HDNAKouLNm(YR7esew((N4JQBL40XFrKg037U((yxBub)rEvRIHDw(m0eH(TZZUrb6P9ePI5J11eK3jM(9IdrjxSO1L8HsZvCHc7XR7pyq4TyqaF1khx(IlMtYOstu)oHRi51EYfLZQsRBLfk1JwC5P2RIFT3in3ZTatVq)wKzxS7W7IkYGP2p4MARFvBTV47xPmsQFPUefQSygSY9RSg0Mh00RHy2qAbApmg7g6HDpZMnvryYeCYwPuEvdrMRXWm)pFL81V20EVlHmu6furiB)oK7Y5G423sIBQ3xEp(evqErHEFKeXTYFcdW5qdaVI95z)ZOZF(pAsYSjvFQdn7WOUTGFQIeF)v)tXwy7Jy1XQMehA8sqTwmYUbletlDZMNoQ62syt2nUEbUbQHaj(gZYU6t(IJGNpHgN6vZQLRzXGz1bZQN5Mv1xiKbRSNXwznMU2OHOKBN5CLzAoyqFWG(zLb9XOVbxyRW3xaXBNZTUArmT9(hzRVuxwslTzCdVzsL8E9vb9ijS5kdaTPbxpBk3L4Hgs6uAADdtm5BkxMwETclz367mzPHtZffF8GF2w6N1Gzp4SDWz75LZ2bB)FJB7)ygEXShB17b(g0287z7GC0hy5iwUmMkTiCjSq1al6YDsFM2pnouS7z4qZw)F9pF3TptYOpz339ZZMm7ZtNnz(KjtU7wAwSn)UF9UBnivOOFEkTCrGY39VE3TC0dksPJU72LzrGEwu4D3(XGB0c2XDfW))2vK1H7JlSrPkhmxALLuUW8GkrtP5wNl7HU9NNHWvnYT9Q9bhwHnMJ7PG)sxG3iN3Fu9HzUVN2zZXKquZH9hvV02CIpT3VcP3lZQOTSNDLR8p6KLpfX(mgIPMESBjYvR)x2qs0NIaFVbcSsn7zc43K6DEBtA(4kh1Bafv(IBu5ltuaarjh8RIHDm17t7(FWO7Tr276L0zpWjyPh(7UTkT5JZSI0sZ8umD6K3nuD2rHQAPMFgMAAU0bMA(oWYquzHnLx(lrZYmU)XGLMgA7hS0wo7VljT)JH2SiSGzM3QTVMtvXLntKTFz9bM1DuZyTOFuBQAFzAlhJvOKUTpUEwPHQ9RPPAx9BuzA3(476Q2Q27M2PvIL6eeY0rmbOkcFj4ekG)hbXmV50)nijClPEqJuAY0GVeq88pGgnQeyyolxAcqsodmn6xp3fqpi3lM4FOX0RH7SRXyVgwByKLUgzjQ)E2Ai02JYOZ1dKXhn9Cj5J00PsTOU7L0pnsI(Vvz6FJOwm(GNNTycl2xtFCvevzwi(JhTPeJnfXRf(OuTRwwzgnTmlk3m3lxbk6GSeiLZ2Lvy5w9yGNIYR6Zkw)uSRv)m2yIP3CJi0Uulyr9CUo(WJopQD2ZPiJPtBdKz(jhzumYtXht)SMrsFvdUETGu0z2q(nPeS9KupYelMz6sgJse5NR6b90C(XVfPhF88JpdjBRVClizZotfns4fT2fg6GAYSFmpH6RsT(OAVDHsnJEqx64wDCT(Gb1SZUmsomLFCRkhlE1i7MI4nnbXRWvZARC0O3MGuRidSynwtadDnOg2n)iCQY6sxSj6XnbfBGzXwy6ePu)fF6OofKpYmRgLs1ssYIXGSiiknXjBeys036bgRfDg98VNTSsyEURhwhhhBzQ0)G11m8nKl9XgHfgeesSI8mQN7iefYNz0LRpNqFouOR6dJDGT2OvU6BKLyNJulAJoeEHsyevbyO3gZqpGgrLSpiVSKr5c2hZFiyAGKPgSetdHZjAAA2Nqbb9bt(F5iDBxnkjkvrhGsjyZP(JMiodzXMCU8Oh0i6ISfxn3Zyl7A1TwVt99nlMZap2INk3eTgbUWgUCp3StNSUY0lyvCGY9NRXoZb0XCozS1KVLUW0DcMHC6sojax9UJp1BrTfSySBhuRYoeiXz2b3wYVnkzz4UWL03lq6m1100LgIQL5RBk1xR6sCUyv(usXfsV0ZB72bvLP0oNzaLerfdW0MoASykp1iNXSaTxmLsMGP7auMaB3Kpdj)FyI2b9PKWnDT0BeMgjm2sS)LNtv(x6WxEF6TTH4cMB6WR34hU4aUdY9Kq9Y4C0iEh7LzIfNjDMxi8fXst688(pjJHayoPvZCK9oEyQxXWe0v2w)uO0JiJqzDtulYYEOPzppmtfAQJSG5NJTOZUITRZuN9OaVSCcBuHaACqI5X1bYxUyPtpCyekBOblMmgZvnT5SDMjyAxVZO5yhmGRxmfDjGR0O1AQUzGRAAlF7m9R7tyeYyFZplPMVAr6RNE7fzOAmwnIQSsVI(WGf12GMQEaa7r2ODuw5CeA(m91I3PpgvHnP4(0Ia2REiM3mPoI8bE6Gx9dwPGM6NdOVCNe3TpzjmYtfm)A6(Kv5vzQFo3YXwM3RElnpWcQEpZst36ysJxHn)D9ar6rK1oUGh9JUQRy9E10zLLvUs8xD8RAqxihluHUOidx6YYk0tyZilOdwyl4Ru0PbzSC6NFFvszCdSiCACvzE3ykLNi83j2ctb6Z4b445nc)Wy08HWyK71yh9mtuEryKt7BF988Ej3Z5ryX6S6(CBxKhofPZqqUlIhSHYyFBD)VYpq8i564eW0alhJH2WDX6TDzSyhlNBwmLEUCAyx)Wyjy3Qv8ByQ44(RCfi4cxO8yr9Ngwmnpf8(WJRPjWePXoA58tHEOi8tvfBbQYPVsP4s(TOCZ7zI9r1gUiWvnxlvWuV16vB24QONR3sL6mBM6QfuVHA1kAAPSZ1l(s9dWfJF32vi0(cL7e38qRtUS1kLB7rEMHGT94IGGGoXqNmVY21q67NHLybKITcphvI1Uvzw7EJ(8BqKZjqTXBA75t1(wr0bBrw8YYqKJDz46IDql9T)ySHpgwHUhBMZ3YRkN0KMwe8us0AWWe8r03l4dyvnhVQlXRAMTQKH7G65q1Ed7WTo6JcgRJz1dcZCYOock74UVJD8cp21B8479vES3VZJh3LE04wpY0NWMDKJL4wnBh29fPUC8VEgJgZaWBmVgmiC9olC99VTZvqtz8Ax3)F(alIC0y0ie08xxwfhCvWZAsohTov5U6PtC)oQ)mOlCMPlGD(bDzOT3d7DqrQUIe7v3QNyqFiiObldNxwgA72iID2RQgErgACia6qatBz96QErxf(7QS)GW)zMWp6rWUfUfTyTv4yuTgvxJwTppO9u5k0V18JtorFKO(GI)5LIFBxPACVEDwotSjttNoFqQ5mtQP130ugW0KxS11wh)o5dF99ivtq(OhOg0koV0kA7EgvSjkViMeuqcn2QeLL0D6voYWKyyRs7NDf9J0kOAOxbIIrDXraqPcU7C7h49lp8()2T2ThV1doAuZpyDy8zE74Lme2ZzOQQ5UQIPQQDMiuvwX2nXb5GZk5aS9XUYoytd600(8rC64gei(ylq44HIO8ybWwjD672b9jvR6nlquTYRrmX1zpGEJBgzC5jOpOtE2Zw3FRKRU)DXnUFlUilh1HCDqn(JRAS7Rl0xCCGRDEgrNGL3ZNEWDspa0C1zbdAZVrT5HWTphvhDDph)sBVva2VeFEO3KnPt7YmhGOpqCjpVfPoL34rjVsMSdxnWb7gVf7gJDUvo8e4Lwnd7J)5LTgQLeSlJH9loRDlhSJ6lsnZFFsu6(OiWLyPdLd2N5G)GvJ3Mvd81HDC5tzCojJkAr9nfUIKx)TmwofpT(vwOutBXLNC)p(1E6oDpphu1d97tjIWNsOXNsDLbBYFSTjJD8sWV67osO5Io24omkkTwUGsXOrBEoXVgcbeRj4DcAA1e9QvoBQI8Mj8kBMsfvTezkqdRwXzR6b2RxH9hUaV3L4pk9NQidUFhYvCEqA8BiPr0RfQL3Tcp3z943fbvCpfNY4Oo0uwC94sJRLuDlZFRVnK3)GJm4AdPWvJC46)KCqa8XmpzvDJdoEj4wvWsKRi2G6O9rd0TbZMnzI53VK5AJe6GJGE2rWX82o5iE9tPHSE2kC5cQmyfEWk83swH1xSMbJYNqJY))T3vVYjomq4NLRXH0bzUckoAZqtUuqpgpGmXdcShlJtURGN9S7kzHalzlZC3mHmQkbBRDxR9pjlP97)Cq5HvK7aLzym4(g93yMUH4)H4)3VX)JCxP8C99iNcg7Dov(ZF3vRfHmBC7rdJeBTkQNkx2zvWLF52H(Y9td9GxT4xpnrMhfCq7bQkVWnmm9NVtzAVbCKrRmUCLz1XzV(d9hfsp7F65R63d5Od5OVJZrhsv8nkvXnxCR9t77k8T1KnDSk19xdSd2zFHTZQOZJMS8(dgC)239mRUWCF5jzkPA2y7iQQSUfZ0v0BWe31UQ79moh3UpIJL1z1wSWHUI6wGSRY4hXAtzzo11geHiFEAm0sSkqls2XomiE00ic5wkZ5iZCTC7mX6KcmRwfH3(dGl7ZRz7bNYgUOsRzspnmF5A5vTcJ1DWz5PvaSxkyCosnmaHaSKowOgZJ59G)NLiK18r5aIAbY1DG4u4bDkgc8i8vb3I)uJXjskzUjj1cqFGJ842mFDYHy0LOggYlr5YKISnWL2IEpYkznrE3yTBRgqr07wuMo2GaqqVyo7pXOpVPewLVDlhE7yPSdcOpse5qMjh9S)cDDn9eUpfANjHuBBmYFvvGLiP(QXSdRH)Qa3dL7n1Yy8zMb9eGcIXxU4f4NNwnhAJ7oliqwfqmffqjDsFa00)or9PbjQBa1cmFDdjTpOuYqsVUY6scAZf7qoHhXqmFnnD4szFW67TjLJAjMt0WkSHOFEUqAYiV9ShqOm9HhhY7MfJfxH57gt5UEzmaprmVrCXreUZvX5rucH4HVv0gNhT7BHP(wquSKk(hQWX0nWiKADGGaiwW7OzCGwKKMmP0dqPFyFu1iFTZJtdIauLVLxUCXC2UmE2PvJEoVKbrJKJXy5N]]
)
spec:RegisterPack(
    "Assassination (wowsims.com)",
    20261204000,
    [[Hekili:S3ZAZnUns(BrFrHS2uEKKLNzsklx1EVtQDZMADUB)MOPfHS4zksvKu2XxPY)2VgpijaiAqkAkhRz5UvnrgGaO7g9l04rVC6YFB5Tb(5KL)YSjZ(80ztMpzYKL3M)YoYYB35V6r)hGFe7Vf(3)CwMFwwySFEys8R358CYZzHBZUyvYwx6h)suIFaTdVFFyu(pfV8EJ9D2oYQL3(3)B)N)3)7)OVCxU82nHbbeE7izRSpI)4R3LVH86DIY(06KuYtK0xVlGS2FFu(R39N)1)YR3bfd)sRF2h(jkuK9P0Kh2t(uWUSp5Vlk7tIMEb8hx8)MLe7(9WGK6hNfbOra87e6GgM96D(bbjXFh8JhjVKDXR39V5N7)JgagN)6p9BqNSjpFx2p(Pp9qy(M93tH)pP9PUqFcWS)87V)Y5FDwW61)a0T)fOQOW4hE9UDPHjPH5HKmkoffL8Sa))hj)JxV7)Oy8EyFya7tst2sR75neFaW9JH)5Nw9YR39)qcJZefSpJi6K)oLoqrhaBdJPOkqFIIYO4VFejoVOjpt83LetX4FJ2US9z5Igane(3a)Tahtj4(sbWMjgODHXSVgG6BbS)17O8kbq39RjHz05MuY2W4asAXas8xTbOFWVPG3UuYAskjEfHw2tCWpeW7KNJfybauK8CGMrbYBjrKv5mcO)R3ff(e8ZVNsPZPS23hbF9V8R)RqZ3d0(K1VEhmZCpDEyLp0FRO9MpfM8dam52CIFuoanu4ekMZTcGEA4w)0xUaKbstwhgbIk(ROCAzxaWlVhxKXB83d0CVK1R9EyvWIPFF46fI6NmEK4tibx4hfnMXA6bDWo)uINOUx)5A98FAXNEomkYlpXlBF6tHprO9kV1(agtm3Xz57zZe4DyYApOnEa)zM)JK4w1RfFS3QK480KiZDpiB7Vd6N08WS8w1VBtEISfydl63X3VF96lu6NlcO8aghVS8KycaABBySCy9AqiJ3NYD4TJXvEX(DhQvf8BIFgbQZLdnLJInizdW6rs9wTpnRP5PAJiRrW4jgo5UYYqM6VlmWlL8ajMKYuaQXdshIi)x8UNaYPl(8KkWcec8O9eOzHpM17lBdmi14frEXduGr0gLVYgL8KhEicGDqMoodOazJrgx6W9q4)hqyWhoqTwUpWHWNY0WrGasIw8xbvvVE3)fOlrfh5nz8wOApQMMlYGX6Mj8XUSupqTd8F5mAfINSw6r)Mftndxbazi6L)4aRzDfS(BRxBbQOFDnGQOqlWe8jyGulMb7nyYPgqn9qD4CCPPKYEHx9IVZFFEY35AgrUpYpa0fgTpn9LkaT0wzbbjYNQb2B3EqyFKq)zijcrNm87TKGWCtIW91yGAKAKqdhRAQkOscdmEP5EaVOOstdCHfh2hWuHt(98cWbZcxFBXSNStEsSo((yt8pAlHVB2)ENT69UyRRD6hpTMsMkdnnBa50cmZooGP3SCyXAw7MJ6niPVTHPRFydxB)JX0bt8h7wLF9cjL)Ip3BtnLT1e1Br3j3edDjVe2Gw3QqZDVuZr6C4ZaIJzdSTR)R6bddXkqTMh)pbffGAEACvwq5MPgT9i)(UeoPYPSpPGbVCqL(2K0X8MFHCzcyAKPQavruDNbUJ1Dqqy(DtsuGxYosmfYnyZ0F797Z2WakhhCR(kamVnSEf0QLhci5e3dQi1t(XHW3ampE8ygmMhOHlc3cRI(jW1bEVa6dziWyNrIp4Hnjz5GWEwEA4JKI6p4iq)h8tttYjcIsaHjavui4dfG9z38fx4)nM6ircvAiop7cGPlf6(RVQoPQstvG)dpaOe)dUNSjmwXZGhdx9iJuXDrbeFfYJpr8ak2dKCrbK4hauUWlTTKicr8BEOjalIGPd4dOTSiwka9gKos3VlVqm)PDcINBbIUYpJsJPwj1mNQ9bpnBXevqpigSFLTjj)ddgi5bgDoUMtkfC8RarTDmqNpRFOORQkNQWSCiKWvHM0IEIobk6JvjGKb8dEzfmol0Gsr5hQtDNAM)6gv7f4Q0uDI4sMteJuucHpfPsOATwo1HCEpnKv2u0856QkN5v6XIfiWljWpMkYzY5qC)mjp5NzuloVpzlbYA)NLeLuXwOPYHZGWvSOwdJnRvasZMtenvyhPWAFPwPdYOYig8kJqUOsl9nYOoRIa(v0EQipSgTmyry4s0NwyKZ5PYz3wgJr9fNXAcOwarcOBAA5GMX1kUj8HnW6vHLPKRRNT2szcb3hY11gToz1(SAIqfMUf(saZQKua8PAm1HJsSKT(MxUik5MfcAOyeVyf8VMD9G39fEPWr7XognFp)GPIxmFCH7dHXH5HWQ4EQ01bx7g4XMxesEcML9Pmtuo29IHZAagnsapCJaHa6IMvCrS0KfkEBgTRzS84TokzfSY(Ost0nCcTHYZDGtxUimtqHywya5nsQKDEgNRcYk8kRoZ1PBMwD2I)xcWq3xrDbJpiSJYG09WadMdU)44vUQ9da5PWSv0GEqoQH4MfZL7LT7ZdJS1hcvBIpdbQvDJbKGs3a6Eok4sTtYaAFgD9MCv0VHEIUqAXxJgzw2kM4FJYuyussG369PVy1zLUOPv8THXR835VIg5y6YOuKaoizubm0q2gsaFCNDO0kEH)yHX7t2N5X7BxzL4ZfXOOcrQj5Cpb02L(i0HN74yjIu3JZO9XKmyz9pSj)mhlLrL64j422J(NPy4puGHmKOgUHApQZOLccm2GFHEXWkDQwRRftr9Obgdw16pu2gsA3pRtdcMbJ3J9aEjuJt7nOtObVIKQQi30M(9ghoDMDLzUaGqqxnp0JkoM05XuiPSj86fxnPYDWSOWvWInIH(e(H8AC0QHUbqoisPkscUn5JrNrbZEJCzPl705nQPDHN8hpoweiOPhgHHQnOqsL7uP37rXqnDNDfwhBHgC9IPTjex0W9b6B7rCtvR6iK52c9dRJ8FMUulpYVtwTNnBxetzHAwbeQflWwZsqz7nQJsXhXv0aTZCsQ3nEAEWRWKkjmbwuFn4sFcDz49UaQrD7lUct3Eb7QyfbhCk2TIs)(l2iKILaPTjiLfxSbiny7rWRSBF8kGvGYf9CY(4GSstkUNeJk672NSrM0KKTTyThQMA7byY8qIBxxvQre)nzXLIIQfcS6RlSlaTbyvL7PPfo2td6i8rT(60pnJ54tSysRw987gQnYPxrUMcnLJZi8D5SXD3CK9adIUBKJhPTwaQ1gHAIJDVC5qvDZpoovXZwE3tpyASr(06MukQNzpzSfA34giDyegNJ3uDPNlZCRgv6Ut6P(HUSDT(MftDp4ypw)iKdK9DEr5UkQ1zIpWvI(kyqWiVIQpnuxWJ53hYBnEzz(v(r5JF6T4cGcaIJffmPL0urXSJRVBd7rZi8zc1wRCUlR1y1A1BBLpF1AOuv6TsELK1ANsLIwwYCC9IVw)4l02OnAB8DqRQi4FsLdAj6oqydkSsekBwzyiznQbirDn7ooi9YyyE(PlMkvU7bjiv7J7FKW1o7H1(0g(BjWShV0Vbltg9zgm3imgEFssU3JXHRbXoOYBGfeGvZC0AUeTMzgQPCtwW07jlmrp1sJ(iaSQavDha0xhHfhcagPcUCryqfmTJmuAfNLOuDDvAbHstDHXA5Am0RcyEoygUS2xLWNE1fwC1raAudO9NRBdq5AA4V9kSO10446Ia(QLvEC8oOevA3gIRNJ08FNJmx58RC4918yUjLNdmpFWzEANTvZeElGjFEd1Ehg)JSHPYA49wv3zGF0bNxvIPsUUYoTlIgdS5NBS5M0r23(UniKOkKqByprC(aGndI8NzI82pGfvZEMj94mxwyEKd(thz47ixDhzQh4Qp34QTziZGwsHPm5AKmMzuT6GCHl32v7OeNy894a7bX5ZmX5Mms1vMiXUhmD68bEIZoEc2NAGBWu3BC(5ep903Ze99eXah)zghp9jslpI4LtmX27ihnZPxvUZ4be)8nEB9tFSmU3MbiPMp7k4Bu(7QjwP(JpNk2twPY5gznFUtV8GZP4Ay7ySEbtNJLUva9kvPWYvVnMAs5w0o9ZUOt58MXlzWrKZrrWgETGW28RHP5ZRP5kDzyZQ3Sy(XCCHgMX)GpJB40uxTD6S4htVPZ0NrLY7CQO2QtoN9nbNEC5hPDYOPpNeoIB5j9O7qFfTccjxV4ZU0dk0PWo5jPt)yz81TfNr9J6W(ni9(bx6f)6E4y980nXStQ3Sy6b7NZUroQ46Ga7BsGDWr4ZnjoBx7ghSBLsHb1IdFE5fgcXdlx3t8XLTID64VkpdY7DxEFSTnQG)OOQuXWolFgQIq9(TzwPa90EIuX8XQscfx7K(9Q3qrxmV1lOdLQR4mfM9x3DqHWBrHaE0khx(cfMrsPCtu7o(bKSAprHfRQszylkSqoAXLNARkU1EtXSV2cm5c1lQLz2UdVlIidQA)GRQT(Lv1CW3VsAMu9IvjkukygSYDR0g0Mha0RbF2qAb6img7wYHDxVMnvIzsV7kALu5vnezTgdR8)8LZx9Ih78U4YqPvqjMS97qUpLdSBFlXUjFJZD4lub5n559Htexl)j0bNdn05vKphZFgD9Z)jDuMTO6tTRzhg1Ta(jZs8LR(NITW2frRJrjjEVXlbvBXiZkSquT0nDEQGQDnHnP346f4kOgCK4Bmn7YpAkwCE(eQCQxvRwgZIb1QdQvpZvRQgiKbTSNXAz1wU2ObVKBN6CPvAoOqFqH(zLc9XOVdwyr47Ra7T11wxfettVbrMgl5WsAOnJB4DlQK2Rgf0JeXMlnb0MgC9SPCtIhAijnPi1nSWKVPmzA4bbSKCRUZKLko1dk(4b7ST0oRgXEWy7GX2ZlJTd6()gx3)Xm9IPp2O1d8nOT5Nm2b(OpW8rSC)lLBrysyHScw0WDsFOZpngumBz4qZA)F9NxE7tKu6JE9YFz2KzFE6SjZNmzYYBPz91SL)2YB1qvOOFzkTCHJYl)xwElh8GIKgOL3UkneKZc9xE7hdQrlihlZH))TbK1(7JYnHPshmxALLyUq9GmstX5wN73HH9xMHqv1Yf8YJbVV8BmNWt7(lT19A5i(JAm0Zv80bBoghICoF)OgL2Md5PJ(viJEzw4SLJSTCl)rNC5Pa2NXam50jDlbUAJ)Qgs68ua4lAaqGC2MeGVj1h82MK5XfoQ3akO8v7GYxNi1bePCwVme2XuvpD4)bTH3eAVRxs)7aLGLo1xEBvAMhNyfQKw2Pq60jVBG6SJcuvsL9mivxDPfiv)DGLbOff2uESVemlZq9hduQROTFGst54(UKK7pgCZaZcMAEJ6(Ao1(QN38zJbM2Du1yTyCmKq9zJLUUCmsHu6P(4g565AF24QRQ224gwMMQp(Houpn8ZgDD90s(sDcCz6iwaufIVcmc5X)dViM1C6)6f7VLu3PrkoPRWVOJ45aafC8nM)(Bmfx8gtG)iHUgje19yg8Nrh1TCvqhPzSKAED3lPRzKeJFRYm(AETO9b0C7pZ3xDBCvivzE89JhUj5JnfWR5(yHyxT8ACVK2)Rw1FRY7)hvI)NnNOBnxZdTlvCwSBzF)2PpNcm6gT1aM5NCGrsjpfE0TZQ7j9vny61aqrxzd53l4GnNu3rwyXmDtYyyIidxv3PNMZN8TiDYJNp5zazBTLBaiB2yQAw8V2fgQqIwKl0ziJm26Ik92fmv37bvUJBvH16tgu1o7sjzWs(X1QCSWvJKBkG30ceVcxmRT8rJEBmsTcnW81ynbu01Gyy3SJWXkJHUyt4dB8Y3aRInx3isP8BtlhTlPQm5mLQ0TUoneCjtCmgbkc9HDGrhrx(o)7zXqcZmDDF44GylZ88hmgGW3qQNhB6ui9lypfPLth7UdkygtPXMpJqF7tOH4HroWceALD9gjjMPi1CTOd(si5ZqL3eQTr3pdOru24df3mYWmb5Jz8d0dqsL9mIjoWPenTM6tiJG6Kj)VSKDQRMLeLkjdqXeSfq)rJfNbSyReV4Cg0i4ISFwnpYyXyT6kQ3PX(MfZzDpwKsl2XSg7CHc7InyZmEYgkDtEvo9vSzCnoyw6DmlrA7d5Bzi0TDGPiNgFjr3vF44RZwuBoZH621RvPcIE0QL4BTMK9XYY(nLPOLnjoxespP8zrHj55TDVFQsnzNZeGsKOIaORth1XlP3vKZysGYZJsjrq3CakrGT1XNHO)pmr5u9uI46Mw6netbfgBWr)YdLk)lTylVpT22GFbZ1n41B0dBua7o5EsW(c)CuqElBCzSbJjDMwiSfXYQ480KpjLbaygPLtJK9oCOlxXGe0WyREKt6rGriSUjSfPup0CQNdMQcfXrMZ8ZXIWSnF76m2z2lWllxWgLjG6hKyDCDa9lIm60dhgHsgAqJjJWCvt7eBNjc6617myo2cb46ftrJ3BLeTstvvdCvt7VBNXFvBcJqM7B(niv)jksn45TNLHkXyujQuyDfJHgjQTonv9A)1JKrZGS0Hgu)n5RfpkFmScBrX9PgbSN4qmRzfYifVMthCQFkkf4u)CA8l22WD7JxbZ8ugZNt2hhKvLA85ull7pEVATu)0jiB9mnjzRLfnEf263vDePhbwZWcU3pQIUIG7QiZwuwzy3V64JAqxqhdyHkRidw6syf6jOzKbWbZTf8ifDAagdh15EviLHSyoW0yqxE3W5Yt3D)G1m2)pJ7EIJZi8ZnrZNxIr2Jqo6XBO8oRuSOT91t86LehRN2eJRj7ZTnenCmsLGGCTbpycKX(26wpl(aX7zRLdRsdKCmcAdxBQ329MIDcAUzXu6rOPHnOdJKGDbuXVmOItMV0TvGZCHsJf1FAiX0ukW7dnUMKaJLg7uGZpW4(cNhLfSfGkh)k5IlP3IY1VsiMNvB4o7w1CLS2s9wRwTEJR89TElLQtVzYR1VEdvQv00sENRx816N1kg9UTX3ZCyUTcBoO1ve0zPYn9EmZaW2EYoqaqRqOvIxz7Ait7ZGsm3jXIpZrLdSBvsWU3Wp3gy5S2PMOnT9OKAEJe6GUidwzzacMlP1wxItvIAjjj37X4W1Gka4JOpIUhWQAoEvxIx1mtvv4ybQoAzjB2j(C0hfiwfYQ7UJ(I2S4(ZXDja74TaSRxdW377byVFrapUBcO2vbKjp1HqblNca7EWClN)RNgLX0u(gFS)hyUEVzUA7U63KDFKjglibFIf1IlghMILXYQ4Dxv)zmZFJwNmFx9CSTBhLFgKfoVKf(c6Xo0II2E3bZbbP6csSNIQEIa9HaHg0mCEPzOTrae7mkvn9Im1yHb0cdMsa06QCrxz(7kV)aZ)zgZpwScBJzrdABfggLRr20Or9ZdspvMcDBn94KJ0hjOpi4FEj432GwJB1RZ8zITZz605dCnNzCnTDNe4DMc)IPH2483jF6RVNPAQNp6jQbPIZlPI2EPKZ3eMLhr8Yj(ABvIuiDNELL0Uig0k1(zxr)iLcQM6L6rXSUyZ2LQGBo38bd)YdV)pOPD7fn9GLg18R4ggDM3oEjdU9CgkQ22nsv50hilSITBId8bNv8by7JDLEWMM0P5c5J4COnWq8XMHqFJyLnpxSv9SiPtFmlOVZyv3TFr1sprVeBN9a6ntzK2LmG(kh5yofw)TscS(peZ4UT4cFCuhN0bX4pUIX2VwnFb)9rXX6PXCcwYaF6b7zcaqYvLemin)gLMhC3(CuC029b8RT9nIW8LDZb9gFvy0U850xmgiMKN3I8jYB8qBxXt2HRq3GEJ3IEJXw3khEwTsPMH9X)8sxdvtcAkfW4fm1SMd2r9fPM5VpzpCxua4sSCeYbZRCWDqRXBtRbECyhx(((MrsPSwuBt(bKS6pWVflXtzClkSqsBXLNC7pU1EplTVohuXd1lMicZNKRXNszLbDYFS1jJD8sWVI4wYY3Ibw72ckkTwcsssPrBEJTVgCbeRj4dcAUMe9smoBQe)ME)v2mPkQAjYsGgIwXzR4b2BIH5l4VZ7I)hL2tL4b3Vd5YepWn(ne34X8sG6ypva)UWOIBP4u6h1HMsTPhxUnTeRBzsn9Tb8UhSKwtBiVMQLyt)NKdcGlM6jJIB8UJxcUwfSSBkIoOoQFudCBqTztQy(JldN2iIoyiONneGDt8n9gizXF9tPISEwlCzavg0cpOf(BjTWQbRzqP85RszShMoK1koAWhCvT)))T3vpZjpmm4FlSekBqV3Ho8YAVU02b2jKdCO5WKKloKETd8BVsYogdXoFW1HcNNasILuS(YFG1tlr)nMPRp(Vp()TB8)a31KoxRh5tGXERtL)06UATCFzJBtmmsS1QGoQryNubNVYTd9L7Fg6HE1I))4mzEuWbTd8B8m3q)0FUNY06Sgx5U0FQvgNVZS64SxUq)b(0Z9p98f97(C0(C03W5O9PkUJsvC1qZv)0(UcFBnztl7sD3ftAVD2Fy7Ss68Ojld(Gb3B9TI1Olb2NFsMIkNp1omJkRqWmDTZgmXD9p44Zeoh)7(iouuLuzXch6kQAG8SkJFetkLfuux7aor(S4qOLy9wweTJLoiEu3icHtkY4iZCTbNmX6OCmRwjbc9dGl7ZQy7bNYAUOsRzspnCy5Av1TITZTWz5PvaSxYzCosnmaHaSKoKRgZJ59GVZIeYA(OCarnq(5wqMj8GofcbEe9vb3G)uJXjskzUjj1cqxig80MmFDuAi6subd5LOCruEYg4sBrVhznJMiVBmPTrdOi6Tlkpn1GaqqVqo7Rq0N3uclZ2ULdVDSywQa6JeboKzYrp5BORRUNOlm8fjHuBBmYFvvGLiP(QHS01WNkqWq5EtTmeFM5qpbOGy8LlEf(5XvVaTXDNfeiReiMIcOKoRlGm63tuFCqI6gqTaZx3qs7cYHmK0lRSUKGwFXwKt4rmeZ3JJhUu2f83EDs5dneZzA431q0pnxinzK3E(yeYphpziVBwmwCfMVDSx7YTXa8eX8gH5hqmaxfNhHBdIh9T2K48ODFnmTVL(blPIhPcht3aJqQ1bccivbVJ6XbArsQZKspGg3)h5kponicqv(rwXYfVW2LWtoU6HNZkyq0i5ymw(Zp]]
)
spec:RegisterPack(
    "Subtlety (wowsims.com)",
    20261204000,
    [[Hekili:S3ZAZnUns(BrFrHS2uEKKLNmjL1u19CVKA3ztTo3TFt00Iqw8mfPkskpXxPY)2VgpijaiAqkAkfRz5UvnrgGOr3n6x4zVC6YFB5Db(5KLFz2KzFC6SjZNmzYY7YFzhz5D78x9K)JWpI93c)7D7FipIK)YR3781KVMfUn7QvjBDPF3lrj(buy9W(WO8FoE5dgbB2oYQL393)B)5)7)JFktaTL3TjmiGWBcjBfA)8tVEF(gYR3lk7dRtsjptsF9(aYA)9r5VE))YV(xE9EO4xVxce7d)aTBZ(qAYJ7jFiyx2h83fL9brRUc(JR(FZsID)Ea(P(XzraEha)oH2FHzVEVFqqs83b)4jYlzx969)7(5()Kb8W5V(Z)gaKn557Y(Pp8HhdZ3S)bkQ)bTp1fGjGU(ZF4HRN)PzbRx)Jay)lqvrHXp(697sdtsdZdjzuYjkk5Rcs)FK8pE9()ZI(7X9HbSpjnzlTUVUH4diUFm8p)8kG2)FiHXzIc2Nrea5Vt5duYbO2WykPc8NOOmk97hrIZlAYxj(7sIPu8VrBx2(SCrdGgc)BG)wq6OeDFPazZeD0UWy2xdy9Da1)69uHJaaC)AsiWWbWq2gghqsl6qI)Qna)d(nf92LswtsjXRi0YEMJ(HaDN81ybvaifjph4zuK8osezvoJb6)69rHpd)87PC6CQy8drWx)LF9FdA(EG3NS(17HrMhOJdR8b4TIcnFko5hauYD5e)OCaBO4jumxgfq90WT(PVCfi0NMSomcul8HoLYMa8LdXfz8g)9ap3lz9AVhxfSy63hUEHO(jJhj(esWv(rrJzIMEaa25Ns8e196VudY)PfF4RHrrE5jEz7tFo8zcfQ8w7dumXmGZY3ZgjWbyYApOnEG8zM)tK4wb1Ip2BvsCEAsKzWdA0(7a4KMhML3k4Un5zYwqmSaUJFy)61xPaNRcOYag7VS8KycGABBOVCyqniKj7tLo82XKkVA)Ud1Qc(nXpJa15YXMYEXgMSbe9iPER2NM104uTEK1iO)eDNmOS0LP(7cd8sjpsIjP(061KbPDrK)lEpqa90fFCsfAbkbEuibww49zDyzRJbTgViYlEGbmIwV8jwVKN84JraUd60XzahiBms)s7Uhd))agdE3bM1Y9bje(qMgncmqs0I)kyQ617)VaBjQ0iVjJ3cv7rT0Cvg0xFEcVVll1dm7a)xUGwH6jRLE0VzXuZ4vaWgIE5po0AwxrR)261wWk6xxdPkk0cobFcgk1IrWEdNCQHutpuhphx6kPek8Qx8D(7Zt(oxZeYdr(bGTWO9PPVuHOL(klyir(ulWE72dk7Je2pdjri2KHFVLeeMBsfUV6duNuJew4yvtnbvYyG(ln3dKffvAQJl84W(aMjCYVNxGoyE46BpM9KFYtI3XZJpX)O9eE28)DM96Dw811o7JNwxjtLXMMDGCArMzhhY0BEoS4nRDJr9gM03(W0TpSHBT)PyANj(JDRYVDHKXFXN7TPMX2AQ6TaCYnXai5LW606EfAg8snhb4WNbmhZoyBh8RGGHUyfywZJ)NGHcWmpDnuwqLMPoT9i)(UeoRYPeMu0GxoysFBs6yEZVsUmbonYuvGPiQTZa3X6biiC)UjjkWlzhjMI5g8z6V9H9zByiLJdUxFfeM3ggubRA5HaroX9Gkr9SFCi8nGWJhFndgZxOHRc3cZI(zi0boua7HmcySZiXh84MKSCqzplpn8jsr9hCeK)J(PPj5ebtjGWuGkkeIHcO(Sp)dUW)BmnqIeQ2qCE2vGqxka(BVPoRQYsvG)JpcKe)dEGSjmwjYGNcx9eJvXdrbuFf6Jpt8ao2JKCrbK4hbsUikTTKicr8B(staEebxhWhqBzXAPa8Bq7iD)U8c18N3jyEUfe6k)mkpM6LuZDQ2h88Sftur9GyW)v2MK83nuGuey0X4AbPuiXVcu12XqD(O(Hcqvvo1GzzxirRclPfqIoakGXQeqZa(bVScbNfAyPO8d15UtnlF9zv)f4M0udI4AwqeJumcHpePYOATvo1UCEp1Lv(u0I56MQG5vGyXee4Le4htv5mfCiECMKN9ZmAfNdt2uGSc)SKOKkXcntoCbeUHf1AyIzTcrA2DIOPc)ifE7lTkDqMugXWxzcYfvBPVjg1rve0VI3tv5H5OLbtcdxJ(0IJCjpvj72kymQVKmwtaZciAaDZslh1moxXnHpUbMVkmnLCD7S1Mktie(qUU1O1jR2NvtfQW1TiwcyuLKcOp1IPoEusLS538YvrjFEHGhk6XRwb)RmM0Qv8Oi0foVWSlDvtUIiAQrrAqYXiOMFWuXlMpUi6KW4W8qaJFUmYe32h)qLdRJJaNxZv5X7BuYhyL3rLMO72eAdvItYvot4urkxe415KBl0E3NYye8)sGg6HdQl7)aGkG51hooU)nTFaM8Cy2k6IiqoQU4ZlMldLT7ZdJSbdHPcXNHG1QHfatwiDdOlFu4LkqYGrJm6834M8EdqIoXuXxJUsNSzGW)gLHWOKKaV17tFXQZ)Uy5s8THXR835VIAxIoTefXTdsgPbd3KTHeiMXzhk9kweFty8(K9zECy7kBuCUyo)vesDXucm)40NaaEPtJLes9i4I2htYGPj)4M8lCQuMuQtNqyqp5FHsH)ybfYiIA0gQX)otwQ22neNLxmmZHQ5oAXUFp6YPnrx0zs2grA1VZjIaZG(7PEGUeMXPqdacDXGiPQgYnTjAVXUtxyxzKlaye0zhdquSKxVX(uOPSj82f3mPkaRSOWvqW7XamHFipNbTAOBOIdIwQIMGBtXy0zsWC0ixxoDj64g11UyglhpnwSWktpmcJuBWGKcXtxBjWyupQ)PAYzecHli7Q4OkwuwHs16i)Vgbt61J87Kv7zFBXcBkSnjWCUTjJQOkHifatLBJ3w)0(txSjAuGOv9CBXv1H8ECSrZHwxfGgBrW82ftBZ64TIUm6Sq26Dx5M5VvQAv67c1S6ZWw6tOtYU3nxy0tZIBW804umqvmbLI9IOu7X9GtTYk0XkMKM22EuwCXwE0G3rHI5U9XRa9oQy(xt2hhKv60Z9K42tF)94nL7gmnjzBlMDKAWa9aozUlXJ8qDnZfR4MSn(IIQTOxMMNzxqB7mO6ZpUF6d95vxte1(Aj0tiXOMWIZSIsRwcGZgTpY58s9nTAxooJW3B0g3t0r23uu09WC8iTz8qdLuyQ5y3byowv3TMJt1QGlVNRhm13iFADxvf1Z8tn2cVBCdSomgJtNJr92fZCR6v6EA6P(HUS96(ZlMcUVSVdbiSdKDREr5ErQbmXh4kXFfciySxr1NgUlmVGZd7TMSSS8k)aaY30aUcOaH4urHqAjpvum7q(72Wo7mcFKqT1k7DrTgRwREBRILSwdLQsVvYZxUw7uQu0YsHJBx8P6h6H2UMQ26Fh0QkwItPYbReDhjSHfwzcLnRCXwznQbmrDLjCCqGYyyC(5RMkvU7bjmv7J7FIW1U4HvyAJ(TS8ZhV2VbptgJ7gC3iCg(qssU3tXHRb1oOYpdt0aRM5O1CnAnZmut5MlHz3twzIEwNg9EazvrQ6baOpxelbeacsfs5If7vi0oYqPvswIs1TvPTuBAMlmwl3IHEvGWZbZ4LvyvIF6vx4XvNaORWafEUUnGLRPlYVxHhTM6hxxe0xTSYdX3bL1E3THvV0rA8VZR)y54R8MyOfsDtgpheEENl80oFRMz8wqt(4gQ)om5hzhtL1WHwf4mip6GlRkjujxxjq7IQXGy(LMyUjBK9DSBdkjQkj0g2tmN3buZGk)fMkV9Jrs1ONzwpUWLfHh5f)PJc8DuQUJc1ds1xAs12CKzWkPWvMCnsoZmAwDqVWL77QDCItm9ECO9G68fM6CtoP6QqKy3dMoD(GmXfNmb7tninyc8ghFoXdp99irFpqmiXFHjXtFy1YJiE5etI9oYRM50Bk3zCPtJgrSU3MriPMp7g4Bu(7Qbwj4XhtRFQ34oznF6AV(GZP4YB7ySEHqNJfWkWELQue5Q3gtnPClAN(rx0HCEZ4LmeiYLOkyd34oSn)Ayy(YAyw9SdB(0To)yoUqdJ4VZhXnCS4R2oD26htVF00hFLY3tdrTsNODITnbNEPagPDu2Ppcfo8dp(v0JUd9T3kiKC7Ip6spOqNc)KNeG((Y5RBlUubh1H9Bq79DU2l(9NWX65PBI5Gu)8IPhSFo7g5OsRdkSVjf2HaHV004SDDECWUTlfouloD6L3WlKiSCDpXhx2kXPJ)kcnOV3D99X22Oc(tPQsfd7S8fOjc17nNzJc0t7jsfZhRQjuCVu63lVdLCXIwVGpuAUIluyoED3bdcVfdc4Rw54Y31WmskvAI63XpGKv7HnSywvkDBrHf6rlU(u7vXT2lrM95wGPxOEtUml2D4SOImyQ9DUP26x4vZl((nsJKQxSkrH6xpF3kRbT5zd9wiMnKwG2dJXULCy31RztLeM0bxrRKkVQHiZ1yyM)xUs(Q3xANZsidLEbLeY2Vd5(uoiU9TK4M8Dw3HprfKxEOZJKiUv(tyaohAa4vSphZFgD(Z)jDsMnP6tDOzhg1Tf8twK4hU5Fk2cBxeRog1K4qJxcQ1IrMnyHyAPB28urv7wcBYUXTlWnqneiX3yw2LFsuSe88j04uVAwTCnlgmRoyw9c3SQ6cHmyL9c2kR201gneLC7mNlntZbd6dg0VOmOpg9DWcBf((eiEBDU1vlIPP3Git9L8YsAOnJB4DlQK3RUkOhjHnxAaOnn42zt5Uep0qQDsrRByIjFt5Y0Wlgyj7wDNjlnCw)r2DWpB78ZQXShC2o4S9YYz7GT)VXT9FmdVy2Jn69aFdAB(nLDqo6DSCelJbtLweUewiBGfD5oPpG6NghkM9mCOzR)V(llV7zsk9HZE5xMnz2hNoBY8jtMS8oAUInB5VT8onsfk6ltPLlcuE5)6Y74OhuKuhT8UvPHGEwO)Y7EFWnAb7yzo8)VlGS2FFuUjkv6G5sRSKYfMhKjAkn36mgp0TFzgcxvldYl3hCy53yMKNc(RTbETml)r1h6zyEANnhtcrotXFu9sBZ880E)gKEVm3D2YE2wgP)Otj9ue7JyiMCsOULixT(FvdPQEkc8dAiqGCoQeWVj1782MA6XvoQ3akQ8j7OYNMibaIuMUxgd7ycUN29)Ow3BIS31ljnEGtWsc7lVRk50JZScvsM7umD6KZgQo7OqvLeGpdt1nxAbt1FhyziArHnL97lrZY8A)XGL6gA7hS0uMXVlPg)JH2miSGzM3OTVMtiW6zBFwFGzDh1mwl6hdPHFwFPBlhJviLuRpUEUEg6N1V6MQT1VHLj36JVRd1tE)SEx3oTuSuNGqMoIjavr4RaNqE8)WlI5nN(VEX(Bj1dAKst6g8laephaOqJVXS(FJP4I3yA)hzPRrwI6EmV)Z4J6EUk4J0uAsTOU7LK8ms60Vv5tFTOw0(GNNTycl2xDFCvevz()99hTjfJnfXRf(yHAxT8HmAcrwuUEwpUcu0b5cGuoBxwHLB1JgEkkVQpRy9tXUw9ZyJj6EZ1Iq7ALGf7wo7VD2ZPiJUtBnKz(jhzKmYtXhD)S6rsFtdUEnGu0z2q(9cjyZPcEKjwmt3LmgLiYsw1d6P5SqFlsc94zHEgs2wF5gqYMDMQM7)RDHHk0O50jpT1ltTUOAVDHs1JEqv64ovCT(Gb1SZUusgmLFCRkhlE1i7MI4nnbXBWvZARC0O3MGuRidSynwtadDnOg2n)iCQY4sxSj8XnE5BGzXMR7ePu)TPPJ2LCzMC(Gv6wxNgcHKjogJahH(WoW4JOtFN)9S1qs3nnwBuEuNQtnTj5SZDcDDttPSL50)dgxcs7j1F7HIvl(1sojfTXwmVkp(nskMPKAbD0HOmKIMOkod12Ohbc0iQaUCCrmLbM5UR1DgEghKewAePrw(FzjdCxnsikvBCdBQTfBCFJ0gYge1yy9xJTOLv357o13FEXCg4Xw6XITGQrGlSawSJvMPtwxP7dPkkQID3QXoZc0XmTRTXEVLUq3ymMvo6c2iax9UJpXvrT5SiuBhuRYTc9OBaX3An38JLC(Bkxgl7JzUynYKsqef(4M32ntPkxFDjZakjIkgGUtb0izKEOoUGzbkV3iLmbDFfOmb2EXEbs()4eLJjtjHR7AP3imvxGgICU8uE2O7X(01CdUANR7WR34h24aw9dFAOEtXho3YobgBWzsN5fcFrSu9np56tsziaMtA58YyVJh66vmmbDDHvpdh9iYiuw3e2ICuhAsQdlX)FqrDKfF8CSLS1wSDDM6mhf41LZpNkeqJdsmp3oq(fl140dhgHYgAWIjJXCttBTzNzcQ2ehHq7ckV(H7TXh7s93cNGIfAS(XCrAM08pw1uWnyNMMQ3TNZoFrqCsVCq2Opkr00EQ2zew3bDNL3gBrs(2ftrxj8ktZknvBqSTr1u9i)1J8iZJlsNvq9NIVw8w8XOk0JXtpA3c7LneZNRtHea6zNKUbG1pqLc6SFoy(nNI(fg4qpks9SFE9dQaVPC)(PjjBTmD3BWIfrneQEeznJl4XTPUfyI15vXbvrzLRa)nDzri6cbHWtXcQbF5w6NoxFzAQPhWWoS4rWxLREc7g1e6DMvtPCJpIT3ZnUIsNnMs5zb)mXwyQqFeFP3DCgHFmmA(4xmY(5Va90suEfykMY6(65X9sUN1dVIXzK(X2U(mCksLHGClepycLX(26ELl(aXZJRLZ(sdSCmgAd3cR321WIDGC(8IPuhYnSFFySeS7Zk(DlvCq)LU8dCHluESO(tdlMMHcop84AAcmrASJdi)8NxB75Qqvo9vkfxYVfLRFdtmpQ2WvaUQ5k7xy9wRwTEJRIPUElLQtVzYR0r9gQuROPLYo3U4t1p6wm(DBphgMxKFR4MdADfl5Uu5MEENziyBpdgiiOvm0kZRSDnK4(zyjwiPyRo1rLsTBvo1U3Op3ge5Scut8g9iBpUTrPd2Im4LLHiO7eN(CBCQY7ljj5EpfhUgmbaFe9n59awvZXR6A8QMzQQIalqTrlRzZoaPJEVGXQyw9WD0N4NLWFoU7uyhVuHD9wfEUVwH9(9k84UyHA3SqM(e2SYSSq4YzuWUVu2LJ)1ZkZywkFJ5oGbHRZSW1p82o9bnLvPTDh75dSOECXKWu8mwwfhCvWZyIehToz5U6PSB3oQ)mOlCHPlGTJl2m027byoOivxrI9Yw1tmO3fe0GLHllldTDfaXoHwvdVidnweaTiGPSaADvVORc)Dv2Fq4)ct4hBTcBJBrdwBfogLRr21Or7ZdApvUcDBn)4Kt0hjQpO4FzP432fTg3RxNLZeBNZ0PZhKAUWKAA7ojWbMI8IPU2443jF4RVhPAcYh9a1GwXLLwrBF3qY3eMLhr8Yj(ABvI0s6o9glzXrmSvQ9ZUH(rkfun0lbrXOE9J9j3DU5Jf)1ho)VpQD7bs9GLg18JchgFM3oEjdH9CbQQ22nsf9YmJTBIdYbxuYby7JT5dGV5Zj(8J5COniq8(wGa)XyO6GmWwjD6BJb9zlR6LHsuT0nkHy7ShqVxoJ0Ukj0hnjhZze7VvYh2)H4g3TfxRNJ64KoOg)(vn2(DU6t437mhRNgZjy5w8PhSNybanxvwWG28BuBEiC7lr1rBxIUp12hicZxIoh0BswHt7YxNFrFG4sEElspjVXdTDLmzhUAEd2nEl2ngBDRC4jjlLAg2h)llBnuljyp)wMV4QMTCWoQVi1m)8KmYDrrGRXs5ihmpZb3bRgVnRg4Rd74YNl4mskv0I6BYpGKv)9cUykEk9BrHfAAlU(K7)XT2ZJP955GQEOEZfre(Kcn(uQRmyt(9TnzSJxc(1m3ssdx0XA3wqrP1Y3ssgnAZt29TqiGynbVtqtDLOxIXztLK30HxzZKQOQLitbAy1kUyvpWERnm)Gf4CwI)O0FQKm4(DixM4bPXVHKgXE3sm9cr4ypZcFweuX9uCkJJ6qtzk1JlvPws1TmhP(2qE3dwYsQnKMu1YtQ)tYbbWfZ8Kr1no44LGBvblzPIydQJ2h1q3gmB2KjM)4syQnsOdoc6zhbhZ7gTL41pLgY6zRWLlOYGv4bRWFlzfwDXAgmkF5Au(4EC7GbZ33XG))3Ex7kN6War)wsdq6GmPifH2mPj5wqpcpGmXdcBpwgNhf8TNDxzleyjlBUueyC19gB0UR1(sYpoN)RcOx4Q)g70TV(FF9)R36)dCJjDUUFKpbb7nUv(d33vRW9LnTDVrqITrnWdgHDWfC8DUTRxCpA4hA1iE(HjQ(OqcQh6G8O0W(T)Cl1P9myBgTZ44NmRUoBD0gVV9CRBpFY8EFp6(E0xX9O7BvCd1QWf8T5fgPBN33v5BRnBA4Pu7hTP7JZ(dhNLtFpAkO0hc4EVTVZSAiW(4VKPG8PJTZAPkecMRXoBie31Bv3Nrcb(6(i3LvevyjchMkk42vdrKLkaf11licj(KqgmseVLLbB4XDshvdIOfKSebQmNuBHCzqk2vlN40(oOLTjf8TqszLwkBRzkpnzG5KwiSrv0nOz1xRaeVKYfcuAybcjejTlTCnpMNd()8aPcZhvliQgrs3aVuHFOtmOWJSTo4A6NgmUrsLYnfP2a8raXJRR8LbXmmLOawYlj5SG0OvWHwJzpkmJMeVBkUT2aOk6nBkpn2qaqrpMG)ndZ5nTW8K1RfWvhpKhlH5i5ah2mLOh9dm1vnt4JsGrrO82gR8VefyjrQpkJhVe(3sI0Om9Mgjd)ntHzcWbXfZN9g8N7x8AaYVTUMSGcz5GWkLaAPt8rJtxot9HozQRa3cSFDdl1hDcByPNISUKHwDWgSt4NyyM)lmS7wPp2u68SYr1mZjA(81W0pSxiTyuNE6qKWthEFxU2SeS4QmFZmp3Ppgdite7BWs3HukEzDEKpoiD0weTXdpv3nL2warXsR47klhtNaRqQ9bsIgzHSJQ1bAXsQ6Ks)aQ9d)R8k7REFCAreGR8JKS5ZELVjseTFXOxsY4q1i1AmM)7d]]
)

-- (1.0.0 settings) each priority's stable id: the store keeps its setting values under it, so a renamed pack keeps
-- them. Hand-written, never changed.
spec:RegisterPackIDs({
    ["Combat (wowsims.com)"] = "rogue-combat-wowsims",
    ["Assassination (wowsims.com)"] = "rogue-assassination-wowsims",
    ["Subtlety (wowsims.com)"] = "rogue-subtlety-wowsims",
})
