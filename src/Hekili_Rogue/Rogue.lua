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
    desc = L["Keep {spell:5171} on ordinary enemies when you expect to keep fighting between targets. Raid priorities are unchanged."],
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
    20261204001,
    [[Hekili:S3ZAZnoUr(BrFrlzLT8ijlp7SBz5QUl3RKkzZwX7D5BIMwcYINPivrs5z9vS8V9RXdscaIgKIMsR1eMu1SYaen6Ur)cp7Ltx(RlVFTFgz5ppBYSppD2K5tMmD59zVUNS8(9(RE2)j4hr(7G)9pgV7r)S3EW5RXFnnyx6vRI35s)QxdJ9xtH0JhccZ(trlF0iqt3twT8()(F7)8)(F)NwXG1Y73gSEnH3as6kK(4NE7HSTK3Equ2N2eNqEHK82dRjB8pecF()YV8xE7bO43EOeahc(eTdt)us8thiFA9(0p5Vpm9tI2Cf8hx9)Mgh5(9a0t8JsdbmEn87yAVfK(2d(Rxhh9DWpEM8A6vV9W)MFM)pzalC(R)PFfaY2SS9P)0N(0tbzBp8ifX)K2N6cWeqn)5p(41Z)YS1B28Jay)lqvHbrp92d7tcItcYciPuIjmm(Rcc)Fe)pE7H)JI(7PdbRzFss8oADFDlXhqC)i4F(tRE9Th(FibrPIcoKsea5Vt5duYbO2GikPc8NWWuk97hsIYkAYxj(7JJOu8VsBx6H0mrdGgc)7A)DGurj6(AbYMk6O9brSVgW67bQ)ThOIfRbW9lXbadhadzxq0Assrhs8xTf4FWVPO3(eYgscjAfHw2lC0paO74VgjOcaPizzapJIK3tcjRYymq)3Eim4f4NFpLtNrfFFme(6F(x(JqZpa8(4nV9WkHiYkFaEROqZNIt(Rbk5(mIFygGnu8ekMlFcOEsWo)KxVce3tI3eecQd(qNszta(YH4IuEJ)EGN7fVzJ3tRwVy63hSzHO(jJhj(eY6R8ddhZen9aaS3pH4jQ7T)Cni)hw8PVgeg6Lf7LEi5LGxiuOYBTpqXeZaon7aBKahGXB8G24bYNP(ptIAful(yVvXrzjXHMbpOn7VhGtswqAwRG7U4xi7aXWc4o(XdB2CLcCUAnvgWy)LMfhrauBxd9LddQRdyY(uPdV9mPYRoSpVwvWVj(PeOoxo2u2l2WKTGOhjXB1HK0MgNQ1JSgb9NO7KbLLUmXFFWAVeYtKisIpTEnzqAxe6)Q3JeqpDXNNuHwGsGhfsGLfEFwhw26yqRXlK8QhyaJO1lFH1lzXp9uiG7GoDukWbshJ0V0U7PG)pGXG3DGzTmFqcHpKPrJadKeU4VcMQE7H)lWwIknYBY4Dq1EulnxLc91Dt49DzPEGzh4)Yf0kupzT0J(nlMAgVwdSHWx)9dTM1v06VTzJfSI(11qQIcTGtWNGHsTyeS3WjNAi1086454sxjLqHx9IVZ)qw835AMqEm0Fnylm8qsYRviAPVYcgsOp1cS3(dGY(iH9ZasiInz437iRdYmPc3x9bQtQrclCSQPMGkzmq)LK5bYIIkn1XfECyFaZeo53YkqhmpC9ThZEYp5jX745XN4V3EcpB()oZE9ol(6AN9XtRRKPYytZoqoTiZSJdz6nphw8M1UXOEdt6BFy62h2YT2)CeTZe)X(vz3UqY4V4Z92kB83O6SWCFqeyFYFf1pMQv1AMgAr3l3KEaf4qGru1960m6i1CbYOdC4ZaMVzh4Td(vqWqxScisp(FcgIa3i01MzbvBHguGh532hZzToLWKIg8Ybxg7ItgZB(vYLjWPrMQcm1rTnV2DSEaicM924W1EX7jrum3Gpz)DpEiDldPCCWJQqbH5THbvWQzwaqKtCZvjQx8JcGVbeo94RjXy(czCvWoyw6VaHMWHcyVLraJDgj(GN2gNMbgtsZscEMuuFUJG8FYpjjoJiykRjmf0IcHy0aQp9UFWf(FJPbQet12IYsVcestaWF7n1zvvwcx7)0tajX)GhjBdIueqFoy1ZmwfpeiW8GqF)fIhWXEIKjkGe9eqYfrbUJesifkgSL(a0paxtWhqBzXA1a8BqBk5W(ScZiVSxW8Cli0v(PuEm1lSMYL2h8YSftur91rG)X0TXzFyOaX4ancp6yCTGGkK4xbQA7zOoFupVauvLtnix2fs0QWsDbKOdGcySkg0mGFWlRqWzHgwkkpVo3DQz5R7u9hHBstniLRzbPmsXie(qKkJQ1w5u7Y59uxw5ZslMUBQMSGcelMacVK1(ruvotbFIhhl5f)uJwX5WKnflRWpnomUsSqZKdxaHByrTgMywRqKMDNiAAHFthnRs5YKYig(ktqUOAl9nXOoQIG(v8EQkpmhWuysE4A0NwCKl5Pkz3wbJr9LKXgcywardOBwA5OMX5IUn4PTW8HHPbLPBNT2uLcGWhY0TgTjE1HuUKRnbXcF5IGlGHzscqputO6iwbz7oMnJQxVkm(UfcUQahUAf8VMdgHd)I4w4mIXogDOpp3uXlMpUiGIGOGSayEJVugmHRDx(yJucDrH4ZHeMtlh7X1Wfwa3iXqmYHGAbDA6kbnw6edLUnt21CFE8(lL8lw5XuPj6UsH2qLcZ58LRcsfCiMphqdKKi55NjlRqSI40Kf3o1J0QJw8)sGg6rpQRQ8brCugLEe6yqV8XJtw5M23bKxcsxrxMfYr1f3TyUmu2Dili0gmeg7eFgcwRgydObLSfm(Cu4LkqsbEFkDgRCJ2VdirN6U4Rrxly2CO4FJYqyyC8AVnhsE1A4lDWuRXjyxeyHqdixYnd46HSlGar9olV0VEreAbrhIpK6XHTIr85IvfPIqQP58ibS2L8maWlDASKqQhdA4Hiskmr)N2MDHtLYKsD6ecK7z)luk8hlOqgruJ2q9h1zYsHagBisrViyUpvZ(1IROE0bJbVA9hjBJiThN1PHatH(75EGUeMXPqdacD5SijQgYnTnJVZUtxyxzKBnWiOZVhGOsGjDUpfAkBdUDXntQchmnmyfm9JiaMWpKN1Jwn0TCYbrlvrtWTPym6mjyoAKRldzNoUrDTlIK)4PXILgAA(imsTbdsQsNkqVhvd1SD2vCDSfEWTlM2Mf9IUaGG92EK2uTQoczSTW(WMq)VsNQLh53iRoWgTlwLzHzwbgQT6GTwKGk2B0gLsmIROl9oliPE35P5oVIsQ0Weur95Gl9j0PH37kOgTTV4gmB7fIRIzeK7uS)fLX9xS1iftbsBBrklUylrAW3Jqwz)HOvGOavk6RXhIwNw6sX9K4urF)fLDYKehVRfZ9q1vBpGtM7sC)6QAnIvKtwDPOOAlkw95f2fK2aUQk900eh7PoDeEVwFE6NM(C8V3QjTA61NnAFKZ5L6BAXTCCgHVZPnUJPJSV0IO7W54rAZMG6VsyO5y3Fyowv3bMJt1AKlVJS5M6BKpTUtPI6zEKgBH3nUbwhgJX54D2xg7Zm3QELUJNEQFOlBNWVBXu3Ch77Fac7azVSxuUtLAat8bUs8xHacg7vu9PH7cXCFEyV1KLLLx5h)q(joJRakqiovuiKwYtffZUIbUnSVpJWhjuBTYzfTwJvRvVTvrnwRHsvP3k55IwRDkvkAzPWXTl(s9JerBxVsB9VdAvflFOu5GvIUJe2WcRmHYMvUqMSg1aMOoRFhheOmggNF5QPsL7MlHPAFC)teU2fpSctB0VLL2941(n4zYoZUp6b3XyddgJ4hC1jCe)yCCM3ZrbBavEOY7GPZGvZC0AUgTMzgQPClIWS5kRitpfwJ(iGSQiv9Gp0NfKLGraH4cnmXI4kuygzO0kPArP62j1wcnntvgRLBTsVkqSk3mEzfwL4NE1fE71ja6AEqHNRBdy5g6I37v4nTP(X1fb9vlR84fMRSM6UnSQKosJ)DEDflhFL3CcosIP(wxqBq45JTWt78RBMXBbn5JBisjJr9cl7uSSgo0QaNb5rhCzvjHk56kbAxungeZV0eZnzJSVJBCqjrvjH2WEI58bGAgu5VWu5TF8qQg9mZ6XfUSi8iVWtDuGVJs1DuOEqQ(stQ2MJmdwjfUYKRrYzMrZQd6fUCFxTJtCIP3JdThuNVWuNBYjvxfIe7CX0PZhKjU4KjyFQbPbtG344ZjE4PVhj67bIbj(lmjE6tkxwiXlJysS3rE1mNEt5UYVM4NT1BNFYZLR7TzesQ5ZUb(gL)UAGvcE8XuX(blvo3jR5tn715oNIRvUJX6fcDowaRa7vQsrKREBm1KYThE6NDrhY5nJxYqGixIQGn86kHT5xddZxwdZv2YWgvVBX8J5OknmI)bFe3WzbVA70zRFm9MBtFgzkVXSIARowF23eC6H9FK256M(8y4iUJQ0Jne9vhBDa52fF2LEiLof(jpja9JLZx3wCc7pQdA4G27hCTx8lRIJ1ZY3eZbPE3IP52pJFJCuP1bf23Lc7qGWxAAC2U0qoy3PMchQfNm(YR7esewUUN4JQBL40XFrKg037U((yBBub)rKvPIHDw(c0eH6TZZSrb6P9ePI5Jv1ekUtm97fhIsUyrRxWhknxXfkmhVU7GbH3Jbb8vRCC5lUykjHknr974VMKw7jxSywvkDBrHf6rlU(u7vXT2BKM95wGPxOElYml2LFwurgm1(b3uB9RAR5fF)gPrs1l1LOqPfZGvUBL1G28GMEleZgslq7HXy3qpS7z2SPsct6GROvsLx1qK5AmmZ)lxjF1RnTZzjKHsVGsczh2JCxohe3(wsCt((Y7WNOcYlk05rse3k)jmaN8gaEf7ZX8NrN)8FqNKztQ(uhAw(OUTGFYIe)Wn)tXwy7Iy1XOMehA8sqTwmYSbletlDZMNkQA3syt2nUDbUbQHaj(gZYU8t(ILGNpHgN6vZQLRzXGz1bZQx4MvvxiKbRSxWwz1MU2OHOKBN5CPzAoyqFWG(fLb9XOVbxyRW3xaXBRZTUArmn9(hzQVKxwsdTzCdVzsL8E1vb9ijS5sdaTPb3oBk3LyEdjDkfTUHjM8nLltdVwHLSB1DMS0WP(IIpEWpBl9ZQXShC2o4S9YYz7GT)VXT9FmdVy2Jn69aFdAB(9SDqo6dSCelxjtLweUewiBGfD5oPpt7NghkM9mK3S1)3(ZlV)fsc9j7E5ppBYSppD2K5tMmD590SyB6YFD59AKku0ppLwUiq5L)RlVNJEqrsD0Y7xLea6zb(lV)Jb3OfSJLzW))(1Kn(hcZmrPshmxALLuUW8GmrtP5wNR8HU9NNHWv1YD(Y9bhw(nMd9PG)ABGxlN6Fu9HEU1N2zZXKqKZr(hvV02CUpT3VbP3lZQOTSNTLl(p6KXpfX(mgIjNoTBjYvR)x1qs6NIa)GgcSwo7zc43K6DEBtk)4kh1Bafv(IDu5ltKaarkh)lJHDm1(t7(FuR7nr277L0Lp1ykn9ZV8(Q0YpoZkqjn2tX0PtoBO6SJcvvs9)mmv3CPfmv)DGLHOff2uE)VenlZO)hdwQBOTFWsNAO50886OE1exlbdV6fFhnZc(DUhdTzqybZmVrBFnNQIlBwhtY)mCcZBaQzVwGxYn99GB6(kWy1sPZ7JdtLAOapz9RURaB9BqzA9(476Q2k376(bKIv7ees2rmbRkcFfmS5X)dVqw0c0)1lYFhPEqPuAs3HsbG453afAukWZuwU6eGuXm8uOF1CJa9GIVyIBEJPVd7zVJXonS2ZilnoYsG)dS1OOThvsRR3iJpQ7zSGpstxl1IQVxsV10wsxnoa0Vcdfa8PxXGCP8jmNV6QNHRPx2Bv9CTp4LzlMWITw3hAfrvMLJ)4rBIXUY08SE4PfQD1Y6ZOP9zr56525kqrhKlas5SPzfwUvsA4PO8Q(SI1pf7A7pJnMOhTGweGxRemQAoDhF4rLh1o75uKrpOanKz(jhzKmYtXhD)46rQFtdU2nGu0zor(TcjyZjbFKjUmt3fogLiY)x1dQQ58VFls)(45FFgs2wF5gqYMDMkAurSg1Yv(Yjl)X8e2Vm16IQ92fkvp6bvPJ7vX16dguZo7tiPPhsWTQCS4vJSBkI30eqVbxnRTYrJEFcsTImWI1ydbm01GAy38JWPkJlnY2GN26LTfMLCMUtKs9x8P7Avq(iZCBukvjjmlgdscGO0eNCsGjrFljySw0vmG)9SLTcZZD9W644yltv)5gxtY3rU6hBewyqqiXkYJPo2JquiFMq3oGuc95wHUQsm2b2AVw5QVrwIzosTOn6q4fsHrufGHAB0d9aAevYoV4YygKkyFm)HGPbsICWsmneoNOPPXFcfeuhm5)LL05D1OKOujDakLGnN9pAI4mKfBY8fhTHgrxKTqR5EgBzDRUv8DQVVBXCg4XwC2InPRrGlSHxSNEMPtwxP7fSkoWI9)RXoZc0XCoPT1NVNUq3DcMHC6sAjax9UJp1BrTzSySBhuRY(eiXz2b3wgxHi9mRDUKBA5mRDtPwBzxIZfRIOuk0OWl982UDtvzITlzgqjruXa0TPJglM0tzYfmlq5fzPKjO7oaLjW2T6lqY)hNOCqIkjCDxl9gHPqcJne7F55GL)Lw8L3NEBBiUG56o86n(HnoG9GCpjuFrCokeVL9knYGZKoZle(IyPH9nupKBjjmeaZjTCMPS3XdD9kgMGUY2QNYLEezekRBdArw8dnn(5GzQqrDKfm)CSfD2wSDDM6mhf41LtyJkeqJdsmpUoq(flw6088rOSHgSyYym300M)2zMGUD9oJMJTWaUDXu0LaUsJwPPQMbUPPTuUZ0VQpHriJ9n)SNQ)QiPUE6TxKHQXy0iQ0k9k6dnwuBdAQ6bgShzJMrzPZPO(ZaylEhazuf2KI7tlcyVQIyEZk0rkEaPYDQFWnf0u)Cbak2jX9hIwbJ8ubZVgFiAD5l1LRWmHLTyVx9wQFGiK9EMehVZYKgVbB(7QbI0JiRzCbp6hvvxX69QOZwuw5kXFZXVQbDHCmqfQIImCPllRqpHnJmGoyHTGVsrNgKXWPR(8QKY4gyr404QYC2ykLN48ZeBHPa9z8aCCCgHFymA(qymY(ASJEMjkVOnft77q98iFj3Z6ryX4S6(CBxKhofPYqqURJ5MqzSVTU)3Ipq8i8A5eW0alhJH2WD969DzVyhlN7wmLEUCAyx)Wyjy3Aw8BWQ46eiDfl4cxO8yr9NgwmnpiCE4X10eyI0yhDD(PC3xe(PSITav50xPuCj)wuU(9yX8OAdx04QMRKQzQ3A1Q1BCv0Z1BPuD6ntE1cQ3qLAfnTu252fFP(b4IXVB7keAEHYTIBoO1vSS1sLB6rKMHGT94IGGGwXqRmVY2PM5QnJLybKITcphvI7UvzU7EJ(CBqKZkqnXBA75t18wr0bBrg8YYqKJDz46IDqd9T7ySHpgwHUhB6Z3YPkN3ehN59CuWgWWe8r03J4CSQMJx114vnZuvfH7G65q2Ed7WTo6JcgRIz1dctFYOwck74UpLD8cv21Bu55(kv273PYJ7svQDRkz6tyZoYYsClNnf7(Iuxo(xpJuJza4DM3egeUoZcx)W77Cf0ug1227laFGfroAmAeck(RlRIdUk4zmjQJwNSCx90vUBh1Fg0fUW0fWo)G2m027H9oOivxrI9QE1tmOpee0GLHllldTDBeXo7vvdVidnweaTiGPSSEDvVORc)Dv2Fq4)ct4h9iy3c3IgS2kCmkxJSRrJ2Nh0EQCf62A(XjNOpsuFqX)YsXVTRunUxVolNj2KPPtNpi1CHj106BAkdykYlM6AJJFN8HV(EKQjiF0dudAfxwAfTDpJY2gKMfs8Yi(ABvI0s6o9glzWsmSvQ9ZUH(rkfun0lbrXOU4iaivb3DU5d8(15N)3g2U94WMBPrn)G4HXN5TJxYqypxGQQ67QkMQQYzIqwzfB3ehKdUOKdW2h7k7GnnOttR0hXPJBqG4JTaHLhkIYJfaBL0PVBh0NGTQ3Sar1sV2XeBN9a6nUzK2LNG(Go5yoBG)TsUa)3f34UT4ISCuhY1b14pUQX2VUqFXYbU26zeDcwEvFAU9KQaO5QYcg0MFNAZdHBFjQoA7Eo(L2ERamFj(CqVjBfoTlZmbI(aXL88wKAwENhL8kzYoC1ahSB8ESBm26w5Wtqyk1mSp(xw2AOwsWUmgMV4SMTCWoQVi1m)8Ki2DrrGRXs3k5MN5G7GvJ3Nvd81HDC5tzCkjHkAr9n5VMKw)TmUykEk9BrHfAAlU(K7)XT2t3P955GQEOEFkre(Kcn(uQRmyt(JTnzSJxc(vF3sctx0XA3HrrP1Y1usgnAZZj(TqiGynbVtqtBNOxTYztLK30HxzZKQOQLitbAy1kUyvpWE9km)Wf4CwI)O0FQKm4H9ixX5bPXVHKgrVwOgE3kCSNvLplcQ4EkoLXrL3uwI94stSLuDlZpSVpK3n3sgITHueRwoI9FsoiaUyMNmQUXbhVeCRkyjkweBqD0(Og62GzZMmX87xYITrcDWrqp7i4yEBNSeV(P0qwpBfUCbvgScpyf(BjRWQlwZhAJY))T3vVYjomq4NLRXj0bmxrkcT3KMlPGEmEabNheypwgFjPGN9S7kzHalzl7jfbgvLGT1UR1(NKL0(fck3Aq5(vK7aLzym4(g93yMUH4)H4)3UX)JCxP8C99iFcm2BDQ8N)URwlcz242idJeBTkQJkx2zvWLF52((Y9Bd9GxT45PtK5rbh0oGQYlCddt)5Ekt7aWrgTY4YvMvhN96p0Fui9S)PNVQFpKJoKJ(gohDivXDuQIbxCR9t77k8T1KnTSk1DxdSd2z)GTZkPZJMS8(dgCV67EMvxyUV8KmLuoBSDevvw3Iz6k6nyI7Ax19)uoh3UpIJfvPvwSWHUIQgGSRY4hXAtzzo11geHiF2MyOLyvGwKSJDOx8OUreYTuKXrM5A52zIvj5ywTscV97bx2NvX2doL1CrLwZKEAy(Y1YRAfgRBHZYtRayVKZ4CKAyacbyjDmxnMhZ7b)plriR5JYbe1aKRBbXPWd6ume4r4RcUb)PgJtKuYCtsQfGUah5Xnz(QKdXOlrfmKxIYfj5PRHlTf9EKvYAI8UXA3gnGIO3UO80ydcab9I5SpIrFEtjSmB7wo82X2WoiG(irKdzMC0t)e66Q7jCFk0otcP22yK)QQalrs9vJzhwb)vbUhk3BQLX4Zmd6jafeJVy(FHFEA5lqBC3zbbYkbIPOakPt6cGM((e1P9suxdQfy(6gsAxqPKHKEDL1Le06l2ICcpIHy(2Mn9xk7cwFhMu(ydXCIgwHne9ZZfstg5TN9acLPpmQpVBwmwCfMVDmL76LXa8eX8gX5hr4oxfNhrjeIh(wrBCE0Uhct9TGOyjv8VuHJPBGri16abbqSG3r94aTij1zsPhGs)WEVSw(AMhNgebOk)xwXI5VW2LYtpT8X)KvWGOrYXyS4R]]
)
spec:RegisterPack(
    "Assassination (wowsims.com)",
    20261204001,
    [[Hekili:S3ZAZnoUr(BrFrHSYwEKKLNz2TSMQY9EtLmzR49U8nttlbzXZuKQiP8S(kv(3(14fjaiAqkAkVwtysvZkdqa0DJ(fA8OVD6T)6T3SkSGC7xNnz2hNoBY8jtME7nfpVJC7n7cx(y4dWpsc3c)7FkppmppkjSikn5L78(w63YJ2MFXY0T(0p(540Wv0o8(9rXf)CYT3BTVZ3rwE7n)9)2)5)9)(pfQ2L3EZMOvRi82rYx6Ee)PxURyd5L7eL9H1PzKNizVC3kY6W9XfVC3F6x(lVChum8lJ(zF0hOqr(hYsFyp5dR2L)HWDX5Fq00lG)4I)380e)FagKSWK8yanwb)oLoOr5VCx4QvPj)b4hpsEo)IxU7FlSi8NSamE)1F(xHoztrXU8F6dF4HOIn7VNc)FW4t9H(eG5W53F)LZ)8SvRx)Jq3(xGQIJsE4L72LfLMfverYP4uCC63e4))i9F8YD)hYX7H9rRyFsw6wADFBdjea8We4F(5Lp)YD)pKOKCrb7ZjIo5VtPdu0bW2OekQc0N44Ck(hgtskKn5BKWDPjum(xPTlFFEHObqdH)Dv4wGJPeCFwcS5IbAxuc7RbO(ga7F5okVYkO7(L0OC6CtgzBuYksMCajHl3a0p43uWBxgznjJKSKql7jo4hb4D63seybauKIcGMrbYBiXKLfmcy4l3fh9e8ZFGsPlOS23hdF9x)L)vO57bAF66xUdMzUNopSme6VL0ElKctHRam5McsyCbanu4ekMZTcGEw02WSNVaKbYsxhfdIkHlPCA5xaWlVhxKZB8pa08G01RdEy5Qft)HO1le1pz8iXNqwDryC8ygRza0b7cZibI6E5pxRN)Jl(W3IIJdksdY3N9u0teAVYBDiGXe7DCEXE2mbEhMUoaAtaWFMh(ijPv9Q8JdwMMuKLgBV7bz7WDq)KveLx0Q(DB6tKTaBOSFhF)(1RVqRFUyfLhW64LxKMqaqBBdJLhRxxfX49PChb7yCLxSF3HAvb)MeMtG685qt5O4cs2aSEKSGL7ZYBAEQ2iYAemEIHtTRCmKzH7IwfKrEGKqYykan4bPdrC4Zb3ta50fFCsfybcbb0Ec0SWhZ69LRbgKAcIjphakWigJYNzJsr6dpedWoitNKduG8XiJlD4Ei6)dim4dhOwRie4q4tzg4iqajXl(RGQQxU7)c0LOJJ8MmEluDavtZf5Wy9Lj8XUS0aqTd8F5mAsXtwldOFZIP2HRvazi(5F)aRzDfS(BRx7aQOFDnGswOdyc(emqQfZG9gm5vdOMEOoCoU0uszVWREXFiCFr6FW3oICFC4kqxy8(SSNRa0sBLscsCivdCWU9GW(iH(ZismIoz43BjRIkSjc3xJbQrQrcnCSQPQGkjmW4Lvea8IIkTnWsloSpGPcN8BfsWbZcxFBXSNStEsSo(2yt83BlHVz2)EJT69MyRRD6hpTMsMQcnnBa50cmZooGP3SC4WAw7MJ6niPVTHzQFydxB)Jj0bt8h7wwC9cfL)IppyJQYFRIZc19rjG(PWLu7y6AvRPAOfdVAt6bqG3dmKQUvNMbhLMlagZoh(mG4B3aE76)QEWYqSeqYa(FckIaZi042SGkTqDkiG8B7s5KwVY(Kcg8YbtgBtZgZB(fQLjGPr2Qcu1r1nVYFSPdicI9M04vbP7ijui3In5WT3VpFddO88W9QqdG5TH1RGwZIiajN4FqhPEkmjc(gG5mGhtIX8azCr0wyv6pbUMW7fqFldbg7ns8bpSjnVauMKxKf9irw)bpb6)qywwAbrquwrycOYcbF0aSp)lFYh(FJPoQKsL2skYVaysZGU)6RQtQQ0eUk8HhauI)b3t2eLOXG(y0YhzKkUlqG6bH8(tKaGI9aPquaj5baLLEbULetisbdwOpa5dW0e8b0wkJvdqVbPPS97kKQrEANG45lr0LH5uAm1kSHWLXh80Sft0b9vjG9X8nPfVBWaX8a1dp6CCnNGKC8lbrTDmqNpRFq2vvLtvixoek4QqtTSNOtGI(yzkiza)GxMKXzHbukk)qDQ7u78xFr3EeUknDNuUK5KYinLq4tr6eQwRLtFiN3tdzLnldF6UQAXcA9OCbi8swfMqf5S58jUFSKNcZTQfN3NSLy5S)ZtJtRylmu5Wzq4kw0RHXM1kaPzZjIMkTB6zOv6GkQmIbVQiKpQ0sFJm6ZQiGFfTNkYdRbmhwKhUe9Pfg5CE6C2TLXyuFXzSMaQfqKa6MMwoOzDTOBIEydSEyyzqfM6zRTuPiW9HctTrRtxUpVMiK00TWxcywLKbGpvJPjCuILS1p98fXPFzHGgkgXlwc)RDxp4DV0lfoAp2ZQ575hSv8I5JLUpeLevebRs8Psxh8DBGhBEri5jyw2NXmr552lgoRby0if8iogecOlkxZfXstwO4TD0UMXYJ36OIvWk7JAnX0Wj0gkp3boD5IOCbfIzHbK3izk25zCUAiRWRS6mxNUzA9zl(FjadtFfnfmENWoQcs3ddmyo4(JJx5Q2paKNIYxsdQc5OgIVSyUAVSDFruSR(qOAt8ziqTUBmGeu2gq3Zrbx6Dsoq7ZPRpLRI(v0t0fQl(A0i)YwXe)B0McJttxfSEF2ZoDwPlAATTCAPBecjGdkgvadnKTreWh3zhkTIl9hlkzF6(8aEF7RQeFUigivisnjN7jG2UShHo8ChhlrK6ECgVpHKdlR)HnfN5yPkQuhpb32Em8mfd)rjgYqIA4gQ9OoJwAiWyl(fgKaR0PATUomf1JgySyvR)qzxiPB)SoniyomEp2d4LqnoT3GoHg8ksMUICBBQ4RC4mz21M5wbec6Q5HEuZXKopMcjLnrxV4QjvUdMhhTewSrc0NWpuxJJrn0nyYdrkvtsWVjFm6mky3BKllDzNoVrnTl8K)4XrzGGMEyegQ2GcjDUtTEVhfdn0D2vyDSdAW1lM2MqCrd3hOVThXnDTQJqMBL6hwhh(n6sTci)gz5E2STmMYc1Sci0iwGTMLGY2BvhLMpIlPbAN5KuVB80(GxHjvsycSO(AWv(e6YW7DbuR62xCfMUDj7Qyfbh8K7wrPF)YncrUeiJnbPSy5gG0GThbVYU9jlbwbkx03s3NSkV0KI)jXOI5UjQAKjlnDBlw7HUP2EaMSpK4211LAeXFtvCrwuTqGvFDHDbOTaR6CpnTWXEAqhHpQ1xN(PzmhFIftA1QNFZqTrE9kY1uOP88gHVlNnU7MJChyq0DJC8iJ1cqT2iutCS7LlhQQB(XZRkE2Q7E6bBJnYNw3KISEM9KXoODJBG0Hry8oEt1LEUmZVAuP7ozG(h6Z216VSyQ)bp3X6hHCGSVZlk3vrJot8b(k0xbdcg5vu9PH6cEm)2qERXlRYVYpQG8thgxauaqCSqYKwstffZUoa(nShnJWNj0BT256SwJ1R1STv(8vRHkvz2k1vswRDAvkAzjZX1l(C9JVqBJ2ORX3dTkzW)ukh0s0DGWfu4Kiu2SYWqYAudqI(A298q6LXW88txmvPC)dkqQXh3)iHVB2dN9Pl83rGzpEPFlwMS6ZmyUrym8(00IGhtIwdIDqLFbwqawnZrR5s0AMzPMYnzbtVNQWe9uln69aWQdu1DaWCDeoCiayKKC5IWGkyAhzP0kolrPM6QmccLH6cR1Y1yywfW8CWoC5SVkHpZQLwCnraAudO9NVFdq5AA4VdKw0AAC89raF9YkpoEh0IkTFdX1Ztz(VZrMRC(vn8(gEm3KYZbMN35mpTZ2QDcVdWKpVHAVdJ)r1Wuzn8ERQ7SWp6HZRQWuPwxzN2frJb28Zn2CB6i7BF3ges0fsOnSNioVdWMbr(ZmrE3hWIQzp7KECMlhmpQb)PJm8DKRUJm1dC1NBC1UmKzrlPWuMAnkgZSQwDqUWNB7QDuItm(ECG9G48zM4CtgP6ktKy3dMoD(apXzhpb7tTWnyR7To)CINE67zI(EIyGJ)mJJN(eSvetcki2y79uJM50Rk3z8vKWInbBdZESmU32biLMp7k4B0(7QjwL(JpNk2twLY5gzTFUtV8G3P4Ay7zTEbtNNJUva9AvPXYvVn2As5w0o9J(Ot58MXlzWrKZrrWgEnIW28RHP5ZRP5kDzyZQFzX8J54cnmJ)oFg3YPPUA70zXpMEtNPp7kL35urTvNCo3Bco94YpY4KrtFoj8e3Yt6r3H(kDTkIC9Ip6tpOqNc7KNKo99LXx)wCg1pQd73G077CPx8R7HNZZt3e7oP(Lftp4(C2nYthxheyFvcSdocFUjX56A34HDRuKguLh(8YlmeIhw((N4JlBf70XFvEgK37U8(yxBub)rxvRIHDw(mufH(9BZUsb6P9ePI5J1LeKx7K(9Q3qrxmV1L0Hs1vCMc7(R7pOq41OqapALJlFHcZjzuUjQDNWvK8AprHYvvPnSYcLYrlU8uBvXV2BkM71wGjxOFrTSZ2D4nrezqv77CvT1VSQ2d((vkZK6xSkrHkbZGvUFL2G28aGEn4ZgslqhHXy3soS761SPkmtMDNSvkLx1qK1AmSY)ZxoF9lES3BIldLwbvyY2Vd5(uoWU99e7M6no3JVqfK3KN3gorCT8NqhCo0qNxr(8S)z01p)hnrz2IQp1UMDyu3c4NklXNU6Fk2cBFeTowLK49gVeuTfJSRWcr1s305PdQU1e2KEJRxGRGAWrIVZ0SR(OP4W55tOYPEvTAzmlguRoOw9mxTQEGqg0YEgRL1y5AJg8sUDQZvwP5Gc9bf6Nvk0hJ(oyHfHVpdS3oxBDvqmT9gezBSudlPL2mUH3TOsAVEuqpseBUYeqBAW1ZMYnjEOHK0KMu3Wct(UYKPLheWsYT(otwQ40mO4JhSZ2s7Sge7bJTdgBpVm2oO7)7CD)hZ0lM(yRwpW3G2MFYyh4JEhZhXYTWuUfHjHfQkyrd3j9Ho)0yqXULHdnR9)L)8T38ejJ(OxF7xNnz2hNoBY8jtME7n0S(A(T)6T3yGQqrFDkTCHJY3(VC7nCWdkszGU9MLzrGCwu4T38(GA0cYXTfW))MvK1H7JlSHPkhmxALLyUq9GkstX5wNB5HH9RZqOQg5AE1XG3xHnMZ5PD)LU6EJCq)rngM5IE6GnhJdrnNYFuJsBZr90r)kKrVmlC2Yr2vUR)OtE9ua7JyaMA6NULaxTXFzdj1Eka8jdayLA2MeGVj1h82Me7XfoQ3akO8z3GYNNO0beLCIVke2XuHpD4)rJH3gAVRxsV8uLP001(T3uLg7XjwrAP9DkKoDYBgOo7OavTuLpdsnvx6asnFhyzaQSWMYt(LGzzgW)yGstfT9duAlh63LKO)XGBwywWuZBv3xZP23xBE5Nbtywdqv71c4Qhsy)myZ0wbgPwj9xFCqA9C5pBCnnf4ACJktd2h)qhzMM)zJUPDafF1obUKDelWQcXxctBb8)iiM5Ta9Fdsc3sQ7ukfNmnOi7iEogqdhvC8mNLTlHEsUcpn8xp)eqpO4lM4FOXuOH7mOXyVgI9msOXrcb(NyXOOThvsNXBKrhnTmkPJ0mIsnV67L0bnsI3VvzEFd5CJp4PzlMW8T20gAfsvMNGF)HBI5UYeLSP7PsXUA5nz0eNSOCZSJCvxrNKLDs5QPzfwUvsgWPO8QXSI0pf7A7pJnNy6TGHhGxQ5mA3YU)TtFofymDkWayMFYbgfL8u4X0oUPN6x1GPDlafDLtKFtYbBpPXJSWLzMMWXWerg0QUtvnNV6Br6QhpF1ZaY2Al3cq2SXurJK(AyEHKKs0ICTodzuXwFuP3UGPMEpOZDCJoSwFYGQ2zxgjpFFgUwLJfUAKCtb8Mwa6v4IzTLpA0RJrQvObMVgRjGIUged7MDeowzn0iBIEytqXgyvYfMgrkLFBA5UDjvOPMjwvUv3zrGlzIJjjqrOpCem6iA4b4FplgvyMPR7dhheBzMT)G1aq(ksT9ytNcPFb7PiTF652DqbZygn2)5e6BRcnesmYbwGwRSR3ijXofPMRfDWxcfFgQ8MqVnM(zanIYgFqEZlJYfKpMXpqpajt1ZiM4aNs00A2pHmc6tM8)Yr2VUAwsuQImaftWwG(7nwCgWITYD55yOrWfz)YAEKXIHB1vGVtJ9xwmN19yrIvUJCn25cf2YnWZoEYgkttEvo9j3SVghmh9oMLiJ9581meM2oWuKtJFLO7QpC81zlQTG5qD761QunrpA1Yw4Gmte1yzX)MYe1QMeNlczOs(YqAsEEB3BPQuF25mbOejQiaM60rD8s5Dl5mMeO98RusemnhGseyBn9zi6)Jt0o1qLiUPPLEdX0qHXwC0V8qVY)sh2Y7tRTn4xWCtdE9g9WffWTtUNeSx6NJgY7yJrtSymPZ0cHTiwwlNNg(jzmaaZiTAAQS3Hdt5kgKGggB9J0spcmcH1nrTiL9HMZ(8WuvOjoYCMFoweMD5BxNXo7EbEz5c2Ombu)GeRJRdOVmYOtpCyekzObnMmcZvnTtVDMiyQxVZG5yheGRxmfnEVvs0AnvxnWvnT)XDg)1TjmczUV534uZNaj9GN3EwgQeJvLOkH1vmggKO260u1RjypsgTdYkhkrZ38Vw8O)XWkSff3NAeWEcfXSMjLrKVwuh8QFknf4u)CA)LBB4U9jlHzEkJ53s3NSkVk17ZPwo2p9E1AP5PFq16zwA6whlA8kS1VR7ispcS2HfCVF0fDfb3vtMvwwzy3V64JAqxqhlyHoRidw6syf6jOzKfWbZTf8ifDAaglhL6EviLHSyoW0yqxEZW5YtpE)G1m2)pI7EIN3i8ZnrZNxIrUJqo6XBO8oXix02(6j29sIJZtBI11K9X2gIgogPtqqUwIhSbYyFBDRNYpq8E564WQ0ajhJG2W1Y61DVSyNGMVSyk9i00Wg0HrsWUGR4x2uXj)x52qWzUqPXI6pnKyAkl4THgxtsGXsJDkZ5hi9qHZJQc2cqLJFLCXL0Br5Mx5e7ZQnCNGRAUwwHPER1R2SXv((wVLk1z2m116xVHA1kAAjVZ1l(C9ZAfJE3247zpm3oHnp06KbDwPCBV3ZmaSTNSdea0je6K4v2UgYK)mOeZDsS4ZCu5y7wLKT7n8ZVbwoNDQnAtBpkP23iHoOlYIvwgGG5sAT1L4vLiystlcEmjAnOca(i6J07bSQMJx1L4vnZwvshlq1rRkzZoXNJEVaX6qwD3Dmx0Md3FoUlzyhVLHD9Ag(wFpd79lA4XDtdnUQHm5Poeky1umy3dMB58F900mMMYxzYeyG56TM5QT7QFt29rMyCGe8jwulUyCyAwglRI3Dv9N1mloADQ8D1ZH3(Du(zqw48sw4tOh7qhkA7DhmheKQliXEQR6jc07ceAqZW5LMH2gbqSZOu10lYuJdgqhmyAbqRRYfDL5VR8(dm)Nzm)yXkSnMfTOTvyyuTgvtJw1ppi9uzk0V10JtosFKG(GG)5LGFBdAnUvVoZNj2oNPtNpW1CMX102DsG3zA8l2gARZFN8PV(EMQPE(ONOgKkoVKkA7LsUytuErmjOGeASvjkH0D6vosRJyqRs7NDf9J0kOAQxPhfZ6InBxPcU5C7hm8lp82)GP2Txm1doAuZVsCy0zE74Lm42ZzOOAB3ivTtFGQWk2UjoWhCwXhGTp2v6bBAsNMRLpIZH2adX7BgcZnIv18SCR6zrsN(ywqFxYQUB)IQvEcGjUo7b0BMYiJlza9voYZEkY(7LeK9VlMX9BXf(4OooPdIXVFfJDFTA(e(7JINZtJ5eSKn(0dUZ0aGKRojyqA(vknp4U95O4OR7d4NB7BeH9l7Mh6n(sA0U856xmgiMKN3I8vYR8qBxXt2HRq3GEJxJEJXo3khEwZsRMH9X)8sxdvtcAklW6fm1UMd2r9fPM5VnzNCFua4sSCqYb7RCWFqRXRtRbECyhx(((MtYOSwuBtHRi51FGFLlXtBCLfkL0wC5j3(JFT3Zs3RZbv8q)IjIW8P4A8PuwzqN87BDYyhVe8RiUJSiUyGnUTGIsRLaMuuA0M3y7RbxaXAc(GGMllrVeJZMQWVz2FLntPIQwISeOHOvC2kEG9Myy)c(79M4)rP9ufEW97qUmXdCJFhXnEmVeOEUt1WVjmQ4wkoL(rDOPuN6XL7ulX6wM0uFDaV)bhPn1gYBQgjo1)j5Ga4JPEYQ4gV74LGRvbl7PIOdQJ6hna3guB2KkMF)YGQnIOdgc6zdby3eFBVbso8x)uQiRN1cxgqLbTWdAH)EslSEWAgukF(Qug7HPdzTIJ6BFW))BVRLMtqyGW)w6fA9M60dEOETJxA7bVlYOblJPadbPt7H(BV7UjedqcpC6HQdNubYUlzFLhM97gEm4gZ0Dm()y8)R34)EURjDUwpYfGXERtL)86UATCFzJBtmmsS1kVoQryNvbvx52H(Y9OHEOxT4P5ZK5rbh0oWVXkUHJt)5wktRZACL7s)PwzuDNz1XzRVq)EJPN7F65A97J5OhZrFfNJEmvXnuQIlgAU6N23v4BRjBAzxQ7UyspAN9p2olNopAYYGpyW9AFRyn6sGD1tYuq(YP2HzuzfcMPRD2GjUR)bhFgX54F3hXPSIOclw4b2WOFLXpIjLYckQRDaNiFsOp0sSEllcoYIhepkBeHWjzjCKzU2GtMyxqkMvlNaH(bWLpskyFaoLLCrLwZKEA4WY1QQBfBNBHZYtRayVKY4CKAyacbyjDkvnMhZ7bFNfiK18r5aIAG8ZTGmt4bDYhc8i6RcUb)PgJtKuYCtsQfGUqm4Pnz(UGyF0LOagYlr5SG0O9WLoGEpYAgnrE3ysBJgqr0Bxuwm1GaqqpFo7lF0N3ucZtoCGdVDSqwSa6JeEoKzYrp6BORRSNOlm8fjHuBBmYFvvGLiP(Q(S4DWNkqWq5EtT0hFMLqpbOGy8nRFb(5pBxbTXDNfeilhiMIcOKoRlGm6VtuNpirDpOwG5RBiPDb5qgsA9kRljOLxSf5eEedX8TWWHlLDb)TxMu(qdXCMg(Dne9ZZfstg5TxEpc5N3pziVBwmwCfMVDSxR(2yaEIyEd)0tigGRIZJWTbXJ(wBsCE0UVeM23s)GLuX3Pcht3aJqQ1bccivbVJYXbArskZKspGg3)VZvECAqeGQ89KSnRxXogXJ(z7dpNKXGOrYXyS53]]
)
spec:RegisterPack(
    "Subtlety (wowsims.com)",
    20261204001,
    [[Hekili:S3ZAZnUns(BrFrHS2uEKKLNzskRPQ75Ej1UztTo3TFt00Iqw8mfPkskpXxPY)2VgeaKaGObPOPuSML7w1ezacGUB0VqJh9YPl)TL3f4Ntw(lZMm7JtNnz(KjtxEx(l7ilVBN)QN8Fe(rS)w4FVB)d5rK8xE9ENVM81SWTzxTkzRl97EjkXpG2xpSpmk)NIx(GXUnBhz1Y7(7)T)8)9)XpMX7TL3TjmiGWAcjBf648JVEF(gYR3Zl7dRtsjptsF9(aYA)9r5VE))YV(xE9EO4xVxQl2h(b6WM9H0Kh3t(qWUSp4Vlk7d8wDf8hx9)MLe7(9q)N6hNfbWDa87e64fM969(bbjXFh8JNiVKD1R3)V7N7)JgGdN)6p9BqNSjpFx2p(Hp8yy(M9pqb9pO9PUqFcGR)8hE465FEwW61)a0T)fOQOW4hF9(DPHjPH5HKmk6efL8voQ)ps(hVE))Py8ECFyqXNKMSLw3x3q8ba3pg(NFAfG7)pKW4mEb7Zi8o5VtPdu0bW2WykQc0NOOmk(7hrIZfn5Re)DjXum(3OTlBFwoVbqdH)nWFlWDucUVia2m(aTlmU4RbO(oa7F9EkZra0D)AsiqWHUHSnmoGKkgqI)Qna9d(nf82LswtsjXRi0YEMb(HaEN81yowaafjphOzuG8osezvEbb0)17JcFg(53tP05u24hIGV(x(1)nO57bAFY6xVhMzEGopSYh6Vv0EZNct(baMCxoXpkhGgkCcfZ4rbqpnCRF6lxbm9PjRdJaXcFyqPKjaEz94ImwJ)EGM7LSET3JRcwm97dxVGx)KXJ4Fcj4k)OOXfSMEqhSZpL4XR71FUwp)Nw8HVggf5LN4LTp95WNj0EL1AFaJjM74S89fZe4DyYApOnEa)zM)tK4w1RIp2BvsCEAsK5UhKO93b9tAEywER63Tjpt2cSHI(D8d7xV(kL(5QakpGXXllpjMaG22gglNIEniSG3NYD4TRGR8Q97ouRk43e)mcuNldAkhfBqYgG1JK6TAFAwtZt1gXIgbJhF4K7kldzQ)UWaVuYJKysQpTEnEq6qe5)I3deqoDXhNubwGqGhTNanlSXSEFzBGbPgViYlEGcmI2O85Irjp5XhJayhKPJZakq2yKXLoCpg()beg8HduRL7dCiSPmnCeiGKOf)vqv1R3)Fb6suXrwtgVfQ2JQP5QmyS(Ye2yxwQhO2b(VmgnH4zrl9OFZIPMHRaGme9YFCG1SUcw)T1RTav0VUgqjk0cmbFcgi1IzWEdMCQbutpuhohxAkPSxyvV4783NN8DUMrKhI8daDHr7ttFPcqlTvkiir(unWE72dc7J46pdjri6KHFVLeeMBseUVgduJuJ4A4kQMQcQKWaJxAUhWlYR00alS4u8bfQWj)EUaCWSW13wm7j7KNeRJNhBI)rBj8Sz)7mB17SyRRD6hpTMsMkdnnBa50cmZooGP3SCyXAw7MJ6niPVTHPRFydtB)tX0bJ)h7wLF7cjL)8p3BJSYFJIZC19HXG(j)vu7yQAvRPAOfdVCt6bqG1dfivDRondosnNdm6Do8zaX3Sb821)v9GHHyfGKES)euebMrOXOzbvAH6uGh533LWiToL9jfmyLdMm2MKoM18RKlJdtJmvfOQJQBoWDSUdiCI9MKOaVKDKykKBWMS)2h2NTPaOCCW9QqbGzTPOxbTM5HasoX9Gks9SFCi8naZPhlMeJzbY4QWTWQ0FgCnH1lG(2ceySZi(h84MKSCqzswEA4ter9hC4O)J(PPj5eorjGuiGkke8rdW(SV8jx4)nM6OscvAlop7kGjnf6(BVPoPQstyG)JpcOe7dEGSjmwHb9PWvpvqQyUabQh4Y7pt8ak2JKCEbK4hbuw4f4wseHiemkc9biFaMMGpG2srSAa6ninLUFxUqnYZ74epxbIUYpJsJPwH1eU0(GNNTyIkOhed2hZ2KK)Ubd4Zdup8OZX1CcsWXVce12va6Sz9dIUQQCQc5YHqcx5AQf9eDcK3hRsajd4hSYemol0GsE5hQtDNAM)6lQ2JWvPP6KY1foPmsrje(uKkHQ1A5uhY590qwzZsZNUBQwSGspkwacRKa)yQiNjNpX9JL8SFMrT4S(Syjww7)SKOKk2cnvomgeMIf1AkyZAfG0S5eEtf2nD00kDqgvgvaVYiKlQ0sFJmQZQiGFfTNkYdRbmdwKhUe9PfgzCEQC2TLXyuFXzSMaQfqKa6MMwgOzCTOBcFCdSEyyzq566zRTuPqW9HCDTrRtwTpRMiKW0n3xcywLKcGpvJPoCuILfRF6LRIs(YconKpIxTc(xziPvrur46cJwy2KUQkxUhn1WiTEYXyxn)GPIxmFSW7KW4W8qaIFU0Ze327)qLbRJdbNxZu5XBBuYgyL1rLMOB2eAdLJtYuEbZPcxo3XRZj1Ml9UpTGqW(loyO7oOoV)daOaQxF44O(30(jyYZHzRObPGCudXxwmxUx2UppmYwFWvvW)meOw1TayXcPBaz5JcUu7Kmy2iJUEpMkV3qprx4l)RrJKAXkqyFJYuyussG369PVy14Fx0CzA5PcZYC2TdskPbf3KTHeWNXzhkTkk8VjmEFY(mpwF7kRuCopMcvisD2ucSE60NGo8shhlrK6EWfTpMKblt(Xn5x4yPmQuhpb3GEY)cfd)bbgwGe1WnuL)DgTu1TBWplVyyLdvRD0IE)E0KtB8UOZOSnK0QDNtecMbJ3t9aEXvJt7nOtObdIKQQi30M09ghoDMDLzUaGqqxDm0J8qE9ghtUKYMWBxCZKkhSYIcxboVhd9j8d51mOvdDdBCqKsvKeCBYhJoJcM9g56YLlrN3OM25Ry54XrrGvMEyegQ2GcjfKNgBjqzupk)PQYzecIZr7k)OebLLluToY)RrWIE9i)oz1(IVveytUUjoKZ0nzuevXfPayPCB826N2FYInHJCaTAKBlSQoL3JZnAg06kd0ylmM3UyABIJ3kAy0lCzR3nLBM(wjQvjVZfZQVcBPpHUi7ExDHrlnlUbZsJJyIsSafXEruk94EWPwzczmXI0022JYIfB5rdwh5cM72hVcK7OS5FnzFCqwPrp3tIzp99pK1uMzW0KKTTy1rQod0dWK5He3Zd1yMZJ4MSoErr1c6LP1z2fW2obQ(6J7NXqFD11yrThlHEcig1euCMfuAviaoB4(iNZl23u0UCCgHV3OnUNOJSVPOO7H54rAR4H6kjxvZXUdWmOQUznhNQOGlVNRhmn2iFADtvI6lStn2cTBCdKomcJtN9r92fZCRgv6EA6P(HUf719xwmfmFzFhcqihi7w9IY9IuRZ4FGRe9LZGGrE5vFAOUW6copK3A8YY8RSdyiBtdycGCaIHfcM0sAkV4IlrGBd7SZi8zc1wRS3f1ASAT6TTYxYAnuQk9wjVE5ATtPsEllzoUDXNRFOhABmvTn(oOvjcXPu5GwIUde2GcReHYMvgS1Ig1aKOgzchhKEzmmp)8vtLk39GeKQ9X9ps4AN9WAFAd)Te(5Jx63GLjJ(DdMB4gdFijj37P4W1Gyhu5xGfAGvZC0AUgTMzgQPCZLW07jlmrpRtJEpaSQavDha0xlIfhcagjbxopyVCM2rgkTIZIxQUUkTqTPPUWyTmng6vbmphmdxw7Rs4tVAHfxDeGgHbA)562auUMgKFpHfTMghxxeWxTSYdX3bLyV72q0lDKM)7C8hlNFL3ednxQBs55aZZ7CMN2zB1mH3cyYM3qT3HX)iByQSgwVv1Dg4hDW5vLyQKRRSt7IOXaB(LgBUjDK9TVBdcjQcj0g2teN3byZGi)fMiV9Jrs1SNzspoZLfMh5G)0rg(oYv3rM6bU6lnUABgYmOLKBktUgjJzgvRoix4YSD1okXjgFpoWEqC(ctCUjJuDLjIV7btNoFGN4IJNO4tnWnyQ7no)CINE67zI(EIyGJ)cJJN(WTLhr8YjMy7DKJM50Bk3zCPtJgHh3BZaKuZNDd8nk)D1eRu)XMtRFQ3ygznF6AV(GZP4YB7ySEotNJLULd9kvPWYvVnMAs5w0o9JUOt5SMXkzWrKlrrWgUXDyB(1W08L10S6zh28PBD(XCCHgMXFNpJB4yXxTD6fXpME)OPpwlLVNg8ALor7eBBco9sbms7OStFekCyhE8ROhDh6B7vqi52fF0LEqHof2jpjD67lJVUT4sfCuh2VbP335sV43FchRNNUjMDs9llMEW(5SBKJkUoiW(MeyhCe(stIZ215Xb72UimOkoD6L3WlepSCDpXhx2k2PJ)kcniV3D59X22Oc2t1Qsfd7S8fOkc17nNzLc0t7jsfZhRkjiUxk97L3HIUyERlOdLQRymfM9x3DqHWBrHaE0khx(UgMrsPCtu7o(bKSApSHIvvPmSIcfYrlU(uBvXT2lrM91wGjxOEtUmZ2D4SiImOQ9DUQ26x4vZbF)gPzs1lwfVq9RNVBL2G28SHEl4ZgslqhHXy3soS761SPsmt6DNOvsLx1qK1AmSY)lxoF17lTZzXLHsRGsmz73HCFkhy3(wIDt(oR7WwOcYlp05Htexl)j0bNdn05vKphZFgD9Z)jDuUyr1NAxZomQBb8tML4t38pfBHTlIwhJssSEJvcQ2IrMvyHOAPB68ubv7AcBsVXTlWvqn4iX3yA2LFsuS488ju5uVQwTmMfdQvhuREHRwvnqidAzVG1YQTCTrdEj3o15sR0CqH(Gc9lkf6JrFhSWIW3Nb2BRRTUkiMMEdImnwYHL0qBg3W7wujTxnkOhjInxAcOnn42ztzMep0qQDsrQByHjFtzY0Wlgyj5wDNjlvCw)r2DWoB7SZQrShm2oyS9YYy7GU)VX19FmtVy6JnA9aFdAB(nLDGp6DmFurgjMYTWnjSqwblA4oPpG6NgdkMTmCOzT)V(ZlV7zsk9HZE5VmBYSpoD2K5tMmD5D0CfB2YFB5DAOku0VmLwo3r5L)RlVJbEqrsd0Y7wLgcYzH(lV79b1OfKJL5W))UaYA)9r5MWuPdMlTYsmNREqgPP4CRZi9WW(lZqOQAzOE5XG1x(nMP6PD)126ETmx)rng6zWE6GnhJdrot0FuJsBZS90r)gKrVm3D2Yr2wgV)Ot59ua7JyaMCsRULaxTXFvdPcFka8jnaiqohvcW3K6dEBt994ch1Bafu(SDq5ZtK6aIuM0xgc7yc0No8)G2WBcT31ljLEQYuAsEF5Dvj)ECIvOsYINcPtNC2a1zhfOQKG9lGuD1LwGu93b2cavuytzx)sWSmV5FmqPUI2(bknL597sQ3)yWndmlyQ5nQ7R5ec8BnB(xatywdqv71c4QhsZ)fWMUTcmsTusZ(4GuPgYHZIXv3uGTXnSm5zF8dDvBLhDD7as(QDcCj7iwGvfIVcM28y)HxuH3c0)1l2FlPUtPuCs3GIOJy5yafCuYXZSIC6j0tIv4PG)Q5Na6bfFXe3dnMcnSNbng70qSNrcnosiW)urmkA7rL0A8glOJ6wgf0rAktPMx99ssKgjD93Q81VMCU2h88Sftk8Tw3gAfsvMFHF)HB85UYeSSU7PcXUA5Bz0eUmVC9SQCvxrNKfDs5QPlkSCRK0GtE5vJzfPFk212FwXCIU3cAEaETIZOQzoD8PhvAu70NtbgDNc0aM5NCGrsjpfE0TJR7P(nnyA3aqrx5e53fCWMt18ilCzMUjCmmHNfUQ7uvZz5(wKK7XZY9fazBTLBaiB2ykVrcFn0VqscjAgEYsl(YyRlQ0BxWuDVhu5oUtfwRpzqv7SlLKLTpfxRYXcxnsUPaEtla9gCXS2Yhn6TXi1k0aZxJ1eqrxdIHDZocdRmgAKnHpUXlFdSk5CDJiLYVnTC3UKR0KZ3Ss3Q70qWLm(XKeOi0hoIc6iA4byFFrmQ0ntJ1gLhnQ6ytBs(7mJqx30sw16kS8B8bJH40AcoUbxXQ5)AjLKc2yblSYIFJOIzmPMthDWldjVjQ8ZqTn6EGanIYGl7xuHWqH6UR1ngEgNK4AA4PPw2FzjdFxntWlvBEdBPWIdgqJ4gYgq1OB9xJfu0Q7uENg7VSyEr3JfAtXwC1yNZ1ak2rmZ4zXqPBdPYlkXUN14GzP3XuTRTXHVLHqxzmMwoAaH4Dx9HJTWvET5fEO2UETk3n0JMbmfFf9uLmwY)VPCLSSnM58yWjLake24M32nRPkxIDjtakrIkcGUrbupzKEiqUGjbkVNjLebDBfOeHI969ce9)HjkhdNsex30sVHyQMan45C5PiTrZJ9PP5gm1ox3GxVrpSrbSAh(0G9M8pCULDAm2GXKotl42IksL4SK3pjTaaWmslN3h7D4qxUQasqJlS6zePhbgUW6MWwKd8qtcEoyQkuehl8pEowiBT5BxNXoZEbED56ZPmbu)G4RZTdOViuJtpCyekzObnMfeMBAARt7mrqvN4ieCNJ51p8Wn(yAQ)w7eic0y9JrJ0kPzFSQQGBWoTovVlqND6ch5KEzISHFuKOP9STZaSUb6oZVn2cN8TlMIgj8kvZknvBsSTE1u9ic2J0iZZlsNfr9N6Vw8w)vGvOhtOEuVf2lNiMnxhbha6zZKUbG1pWMC8SFo4)IDqC3(4vGinv05Rj7JdYQYc)mki6rDQNTZRFqiynLz3pnjzRLL7EdMViQUq1JaRzyb3Vn1TaJhNxfduIYkJa)nDjieDbHqOPyo1GhUL(zW1dttn5GcOdZFe8OC1tq3OMaVZSykLA8rS9EUXikD2ikLN18ZezPqe6J4HE3Xze(XWO5JFXi7N)c0tlr5vSrSK191Zt8LupRhEfJRi9JTn(mmmsLGGClhpycKX(26wLfFa)531YzFPbsogbTHB51B7AEvCGC(YIPudYnSFFyKeS7ll(DxLFrcKUCfmMluAmV(tdjMMbeop04AscfS0yh3q25BV22ZvbQm8RKlUKEZlx)gSyEwTHRyCvZv2VW6TwTA9gx5tD9wkvNEZKJ0r9gQulVPL8o3U4Z1p6wf072EommhKFRWMdADIqUlvUPNp6caSTNbdea0keAL4v2o1CwTzOeZLuSOtDuPS7wLZU7n8ZTbwoRDQjAJUNTh32O0bDrgSYwaiO7eN(ABCQYRmjj5EpfhUgubaFe9n)9awvZXR6A8QMzQkHJfO6OLLSloaPJEVaXQqwD3D0x4Nf3FoU7SyhV0ID9wlEUV2I9(9w84U4IA3CXc5jSvLzjq4YzSWUhk7Y5)6z9zmnLVXCtWaZ1zM56tVTtFqtzTAB3HF2elQfxmomflJLvX6UQ(ZyIkhToz(U6PeC3ok)milCHjlGTJl2u027oyoiivxqQ4LZQNiqVlqObndxwAgABeaXoHwvtVitnwyaTWGPeaTUkx0vM)UY7pW8FHX8JfRW2yw0G2wUHr5AKnnAu)8G0tLPq3wtpo5i9rc6dc(xwc(TnO14w96mFgF7CMoD(axZfgxtB3jbwNPWVyAOno)DYN(67zQM65JEIAqQ4YsQOTVBi5BcZYJiE5eFTTkrkKUtVXswIedALA)SBOFKsbvt9s9iFwV(X(Kzo38XI)6dN)3F1U9aSEWsJA(rNdJoZAhRKb3EUafvB7gPIEzMX2nXb(Glk(aS9X28bW385eF(XCo0gyiEFZqG)ymuDqgkIKo9TXG(mNv9YqXRw6gLqSD2dO3lNrAxLe6JMKJ5mU93k5B7)qmJ72IR1ZrDCsheJF)kgB)ox9z87DMJ1tJ5eSCx(0d2tCbGKRkjyqA(nknp4U9LO4OTlr3NB7deH5lrNd6njty0U81)NpgiMKN3I0FYB8qBxXt2HRM3GEJ3IEJXw3khws4sPMH9X)Ysxdvtc2ZVL5lUQznhfh1xKAMFEs25UOaW1yP0KdMx5G7GwJ3Mwd84WoU85coJKszTO2M8diz1FVGflXtzCffkK0wC9j3(JBTNht7RZbv8q9MlIW8j5A8PuwzqN87BDYyhVe8RzULKsoFG1UTG8sRLpNKuA0MNS7BbxaXAc(GGMAmrVeJZMkXVP3FLntQIQwISeOHOvCXkEG9wBy(blW5S4)rP9ujEW97qUmXdCJFdXnI9ULy6fIWXEMl(SWOIBP4u6h1HMYeRhxQyTeRBzoy9Tb8UhSKfwBinSQLhw)NKdcGlM6jJIBSUJvcUwfSKXkIoOoQFudCBqTztQy(JlHS2iIoyiONneCmVB0w8x)uQiRN1cxgqLbTWdAH)wslSAWAgukF5Quw7KR9)3ExnlN2WaHFwYfs4gKPhYHY1oCjTh4okEabXdcBpwgN2EGN9U7kzHalzjNPhsYOtTXgT7AT)j5F((cTxX7sRbp6Q)w70nv)pv))ZB9)j(XKoF3pYNGG9b3k)L77Qt4(YL2MAfK4AutcGryxCbxFNBh7f33S8drnIV)4CvFuibnaDqEvAyA7pFL60(oyBgJZ46NmRPoBF0gp1Eo62Z3mVN6rN6r)jUhDQvXxOwf(GVTGWiDCEFFLVD2SzGNsDy0MofN9booRH(E0uqPpeW9ZyFNznqG91FjtznlM5M1sviem3GD2qiUV3QU3Yfc819rEQUnV1reEMlk)xh8JezPcqr99cIqIVChdgjI3YYSd8IrPJUbr0csDPavMxQTqUjRc7Q1qCA)i0YXYw(riPStl62A2YZqgyEPfcxuf9aAw91kaXlvCHaLgwGqcrsNQ0R5X(CW)NNjvy(OAbr9is6b4Lk8dDIbfEKX6G7PFAW4gjvk3wKgdiebepRVY3KvWWuIwyjVKKRZQY3chApM9OWmAs8(P42EdGQOpSP80mlbaf9yc(FyyoVTf2uUFVaU6474fsyosoXJntj65)fM66MjcrjWOiuEBRv(RrbwsKMJY4fBG)vtKg60BAKm83SaMjahexSE1ZWFE(LLzi)26BYckK1actlb0sNhIgN()zQpoktDl4wG9RBzPHOtyll9wK1Lm0UdoGDc)elZ8x72nERmeBk9(SYh6zMZn85RLPFzVqgXOo9I7rcp9(PJ5AZrWIVY8dZ8C3(ymGmrSVbR6esP4668iFCq6iweTjapvpoLglGO4Ov8D6YX0jWkKgFGKOrwi7OBDGoSKUoP0pGA)W)DtN91VpoTicWv(Az96vl5hYf5NF5HFuwZHQrQ1yS(F)]]
)

-- (1.0.0 settings) each priority's stable id: the store keeps its setting values under it, so a renamed pack keeps
-- them. Hand-written, never changed.
spec:RegisterPackIDs({
    ["Combat (wowsims.com)"] = "rogue-combat-wowsims",
    ["Assassination (wowsims.com)"] = "rogue-assassination-wowsims",
    ["Subtlety (wowsims.com)"] = "rogue-subtlety-wowsims",
})
