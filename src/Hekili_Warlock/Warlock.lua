-- Hekili_Warlock/Warlock.lua
-- The Forever Warlock (Affliction, Demonology and Destruction, one spec a talent tree: Hekili:NewClass): the Warlock
-- kit with Forever's spell data (ranks, costs, cooldowns, cast times and durations from the Forever DB2 at build
-- 1.60.1.70338, wowdb), mana under the five-second rule (`fsr`), the casts and the five channels (Drain Life, Drain
-- Soul, Wrack, Rain of Fire, Hellfire: `channeled`, `tick_time`; unhasted, as wowsims's rows), the DoTs, Banes and
-- Curses on the target from our casts (one Bane and one Curse a target: each removes the others), Soul Shards as an
-- item count (`soul_shards`, item 6265: Soul Fire, Shadowburn and the summons need one), Life Tap's mana (its rank's
-- amount, its level gain and Spirit, Improved Life Tap's +10% a rank), the demon (RegisterPets: the five summons;
-- Demonic Sacrifice's effects, ended by a summon unless Demonic Pact keeps another demon's), Nightfall's Shadow
-- Trance (an instant Shadow Bolt), Decimation (a faster Soul Fire with no shard; its talent's shorter cooldown),
-- Demonic Sacrifice (the demon out for its effect), Amplify Curse (spent by Bane of Agony and Curse of Weakness),
-- Conflagrate on our Immolate (consumed unless Shadow and Flame keeps it), Demonic Brand from Searing Pain, Wrack's
-- debuff, the talents' cast and cost cuts (Bane, Improved Corruption, Cataclysm, Master Summoner), and the school
-- lockouts (Hekili_Shared's locked_out_<school>). The priorities are the five wowsims.com packs in APLs/packs.lua
-- (Affliction, SM Ruin, Demonology, Shadow Brand, Destruction); the abilities and auras below are what wowsims/forever's
-- five Warlock builds (ui/specs/warlock/dps/builds/*.build.json) cast or read.
-- Research: docs/research/2026-10-15-forever-warlock/research.md.
-- From wowsims/forever's data (MIT, https://github.com/wowsims/forever; sim/warlock/ and sim/core/spelldata), where the
-- Forever DB2 at 70338 lacks it: the live talent tree (ui/sim/talents/trees/warlock.json: its 52 nodes, their trees and
-- ranks; the DB2's Talent table is the older one), the talents' per-rank values (spells_auto_gen.go's curves: the DB2
-- carries the top rank's on rank 1), the Soul Shard reagents (soul_shards.go useReagents: Soul Fire, Shadowburn, the
-- Voidwalker, Succubus, Incubus and Felhunter), the demon each Demonic Sacrifice effect belongs to
-- (talents_demonology.go: Imp 18789, Felhunter 18790, Succubus 18791, Voidwalker 18792; the Incubus, absent from
-- wowsims, as the Succubus: the same Sayaad), the base mana (1373 at 60: base_stats_auto_gen.go) and the starting regen
-- (the five builds' logs at 60, preraid gear).
-- Not on Forever (the DB2 has no row): Backlash, Dark Pact, Curse of Shadow; Curse of Agony and Doom are Banes.
-- The demon's mana is the client's (`pet.mana`: UnitPower("pet"), plain; central fix 27), read, not predicted.
-- Unmodelled: the procs' rolls (Nightfall's Shadow Trance, Revelation: the player aura walk reads them where plain,
-- the spell's glow in combat; Decimation is also applied by a Shadow Bolt or Searing Pain the simulation lands on a
-- target under 35% health, which is secret on Forever), speculative shard refunds and gains, Demonic Energies' mana
-- share to the demon, the demon's own spells, Bane of Havoc's damage share, and future pushback.
-- Credits: Hekili (registration API and pack format). wowsims/forever (MIT) is the reference for the mechanics above;
-- no code is copied.

local Facade = Hekili.Client
local UnitClassBase = Facade.UnitClassBase
local GetItemCount = Facade.C_Item.GetItemCount
local L = Hekili:GetLocale("Hekili_Warlock")

if UnitClassBase("player") ~= "WARLOCK" then
    return
end

local state = Hekili.State
local floor = math.floor

-- The class kit and one spec a talent tree (ids the core's: Affliction 100091, Demonology 100092, Destruction 100093;
-- the client's one pseudo-spec, assumed 1490, only keys the legacy profile the core migrates). Icons: the DB2 talent
-- tabs'. Each spec's package is its wowsims.com pack (APLs/packs.lua).
local spec = Hekili:NewClass("WARLOCK", {
    supportsLeveling = true,
    specs = {
        {
            key = "affliction",
            name = L["Affliction"],
            tree = 1,
            icon = 136145,
            role = "attack",
            ranged = true,
            package = "Affliction (wowsims.com)",
            settingsPage = true,
        },
        {
            key = "demonology",
            name = L["Demonology"],
            tree = 2,
            icon = 136172,
            role = "attack",
            ranged = true,
            package = "Demonology (wowsims.com)",
            movement = true, -- the Demonology and Shadow Brand packs read toggle.movement: the move reaches Hellfire (R8)
            settingsPage = true,
        },
        {
            key = "destruction",
            name = L["Destruction"],
            tree = 3,
            icon = 136186,
            role = "attack",
            ranged = true,
            package = "Destruction (wowsims.com)",
            movement = true, -- the Destruction pack's Hellfire line reads toggle.movement (re-pin e5a9cd2a2d, R8)
            settingsPage = true,
        },
    },
})
if not spec then
    return
end

-- Rank IDs, lowest first (the DB2's), each rank's mana cost, cast time or duration.
local SHADOW_BOLT = { 686, 695, 705, 1088, 1106, 7641, 11659, 11660, 11661, 25307 }
local SHADOW_BOLT_COST = { 25, 40, 70, 110, 160, 210, 265, 315, 370, 380 }
local SHADOW_BOLT_CAST = { 1.7, 2.2, 2.8, 3, 3, 3, 3, 3, 3, 3 }
local IMMOLATE = { 348, 707, 1094, 2941, 11665, 11667, 11668, 25309 }
local IMMOLATE_COST = { 25, 45, 90, 155, 220, 295, 370, 380 }
local CORRUPTION = { 172, 6222, 6223, 7648, 11671, 11672, 25311 }
local CORRUPTION_COST = { 35, 55, 100, 160, 225, 290, 340 }
local CORRUPTION_DURATION = { 12, 15, 18, 18, 18, 18, 18 }
local BANE_OF_AGONY = { 980, 1014, 6217, 11711, 11712, 11713 }
local BANE_OF_AGONY_COST = { 25, 50, 90, 130, 170, 215 }
local CURSE_OF_THE_ELEMENTS = { 440892, 1311676, 1311677, 1311680 } -- Forever's own (class mask 0 in spell_skill)
local CURSE_OF_THE_ELEMENTS_COST = { 50, 100, 150, 200 }
local CURSE_OF_RECKLESSNESS = { 704, 7658, 7659, 11717 }
local CURSE_OF_RECKLESSNESS_COST = { 35, 60, 90, 115 }
local CURSE_OF_WEAKNESS = { 702, 1108, 6205, 7646, 11707, 11708 }
local CURSE_OF_WEAKNESS_COST = { 20, 35, 70, 95, 130, 175 }
local SIPHON_LIFE = { 18265, 18879, 18880, 18881 }
local SIPHON_LIFE_COST = { 150, 205, 285, 365 }
local DRAIN_LIFE = { 689, 699, 709, 7651, 11699, 11700 } -- the 403677-403689 family (15 s, SoD) is not Forever's
local DRAIN_LIFE_COST = { 55, 85, 135, 185, 240, 300 }
local DRAIN_SOUL = { 1120, 8288, 8289, 11675 }
local DRAIN_SOUL_COST = { 55, 125, 210, 290 }
local DEATH_COIL = { 6789, 17925, 17926 }
local DEATH_COIL_COST = { 435, 525, 600 }
local CONFLAGRATE = { 1293817, 1293818, 17962, 18930, 18931, 18932 }
local CONFLAGRATE_COST = { 100, 130, 165, 200, 230, 255 }
local SHADOWBURN = { 17877, 18867, 18868, 18869, 18870, 18871 }
local SHADOWBURN_COST = { 105, 130, 190, 245, 305, 365 }
local SEARING_PAIN = { 5676, 17919, 17920, 17921, 17922, 17923 }
local SEARING_PAIN_COST = { 45, 68, 91, 118, 141, 168 }
local INCINERATE = { 412758, 1293812, 1293813 }
local INCINERATE_COST = { 205, 265, 325 }
local SOUL_FIRE = { 6353, 17924 }
local SOUL_FIRE_COST = { 305, 335 }
local RAIN_OF_FIRE = { 5740, 6219, 11677, 11678 }
local RAIN_OF_FIRE_COST = { 295, 605, 885, 1185 }
local HELLFIRE = { 1949, 11683, 11684 }
local HELLFIRE_COST = { 645, 975, 1300 }
-- Life Tap: effect 0's points by rank and each rank's base level; +1 a level to ten above it (DB2 per_level 1,
-- MaxLevel = BaseLevel + 10; wowsims lifetap.go: base + Spirit of health, with Improved Life Tap scaling the mana).
local LIFE_TAP = { 1454, 1455, 1456, 11687, 11688, 11689 }
local LIFE_TAP_POINTS = { 20, 65, 130, 210, 300, 420 }
local LIFE_TAP_LEVEL = { 6, 16, 26, 36, 46, 56 }
local SHOOT = 5019
local ATTACK = { 6603 }

-- The talents' per-rank values (wowsims's curves; the DB2 carries the top rank's on rank 1): Cataclysm 3/6/10% off
-- the Destruction spells' cost (17778; DB2 mask: Shadow Bolt, Immolate, Rain of Fire, Soul Fire, Hellfire, Shadowburn,
-- Searing Pain, Conflagrate, Incinerate; wowsims's logs: 342 = 380 x 0.9 at 3/3).
local CATACLYSM = { 0.03, 0.06, 0.1 }

local SOUL_SHARD = 6265 -- the item (ItemSparse)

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

local function plain(value)
    if not Facade.issecretvalue(value) then
        return value
    end
end

local function pveInstance(instance)
    return instance == "none" or instance == "party" or instance == "scenario" or instance == "raid"
end

local function contextualInstance()
    local _, instance = Facade.IsInInstance()
    instance = plain(instance)
    return instance == "pvp" or pveInstance(instance) and instance ~= "raid" and plain(Facade.IsInRaid()) == false
end

local function hostileTarget(unit)
    return plain(Facade.UnitExists(unit)) == true
        and plain(Facade.UnitCanAttack("player", unit)) == true
        and plain(Facade.UnitIsDeadOrGhost(unit)) == false
end

local function hostileNPC(unit)
    return hostileTarget(unit) and plain(Facade.UnitIsPlayer(unit)) == false
end

local function targetEngaged(unit, victim)
    if unit == "target" and Facade.TargetPullInFlight() then
        return true
    end
    return plain(Facade.UnitAffectingCombat(unit)) == true
        and (
            type(plain(Facade.UnitThreatSituation("player", unit))) == "number"
            or plain(Facade.UnitIsUnit(victim, "player")) == true
            or plain(Facade.UnitIsUnit(victim, "pet")) == true
            or plain(Facade.UnitInParty(victim)) == true
        )
end

spec:RegisterStateExpr("warlock_alive", function()
    return plain(Facade.UnitIsDeadOrGhost("player")) == false
end)

-- Keep the PvE-only expression available to existing custom priorities.
spec:RegisterStateExpr("warlock_pve_context", function()
    local _, instance = Facade.IsInInstance()
    return state.warlock_alive and pveInstance(plain(instance))
end)

spec:RegisterStateExpr("warlock_npc_context", function()
    local _, instance = Facade.IsInInstance()
    instance = plain(instance)
    return state.warlock_alive and (pveInstance(instance) or instance == "pvp")
end)

spec:RegisterStateExpr("warlock_pve_target", function()
    return state.warlock_npc_context and hostileNPC("target") and not target.is_dummy
end)

spec:RegisterStateExpr("warlock_outdoors", function()
    return plain(Facade.IsInInstance()) == false and plain(Facade.IsInRaid()) == false
end)

spec:RegisterStateExpr("warlock_contextual", function()
    if not contextualInstance() or not state.warlock_pve_target then
        return false
    end
    local _, instance = Facade.IsInInstance()
    return plain(instance) == "pvp" or level < 60 or not (boss or target.is_boss)
end)

-- Player opponents have their own priorities. Restrict damage to a selected opponent already fighting.
spec:RegisterStateExpr("warlock_pvp_instance", function()
    local _, instance = Facade.IsInInstance()
    instance = plain(instance)
    return instance == "pvp" or instance == "arena"
end)

spec:RegisterStateExpr("warlock_pvp_target", function()
    if combat <= 0 or plain(Facade.UnitIsPlayer("target")) ~= true then
        return false
    end
    local _, instance = Facade.IsInInstance()
    instance = plain(instance)
    return (instance == "none" or instance == "pvp" or instance == "arena")
        and hostileTarget("target")
        and plain(Facade.UnitIsDeadOrGhost("player")) == false
        and plain(Facade.UnitAffectingCombat("target")) == true
end)

spec:RegisterStateExpr("warlock_pvp_pressure", function()
    return state.warlock_pvp_target and debuff.fear.down and debuff.howl_of_terror.down
end)

-- A healing attack must not start a new fight or break our observed control.
spec:RegisterStateExpr("warlock_defensive_target", function()
    if state.warlock_pvp_target then
        return state.warlock_pvp_pressure
    end
    return state.warlock_pve_target
        and debuff.fear.down
        and debuff.howl_of_terror.down
        and debuff.banish.down
        and (
            targetEngaged("target", "targettarget")
            or plain(Facade.UnitAffectingCombat("target")) == true
                and type(plain(Facade.UnitInRaid("targettarget"))) == "number"
        )
end)

spec:RegisterHook("CanAcceptCycleTarget", function(key)
    if key == "bane_of_havoc" then
        return target.is_dummy or state.warlock_defensive_target
    end
end)

spec:RegisterStateExpr("warlock_damage_display", function()
    return state.display == "Primary" or state.display == "AOE"
end)

spec:RegisterStateExpr("warlock_drain_healing_display", function()
    return state.OnToggleDisplay("defensives")
end)

spec:RegisterStateExpr("warlock_pvp_kiting", function()
    local speed = plain(Facade.GetUnitSpeed("target"))
    return type(speed) == "number" and speed > 0 and target.within5 and not target.outside5
end)

-- The facade resolves the registered spell to its learned rank. Hidden or missing range gives no cast cue.
spec:RegisterStateExpr("warlock_spell_in_range", function()
    return plain(Facade.C_Spell.IsSpellInRange(action[state.this_action].id, "target")) == true
end)

spec:RegisterStateExpr("warlock_sustained", function()
    if not state.warlock_npc_context or not hostileNPC("target") then
        return false
    end
    if target.is_dummy then
        return true
    end
    local _, instance = Facade.IsInInstance()
    instance = plain(instance)
    if instance == "raid" then
        return true
    end
    if instance == "none" then
        return plain(Facade.IsInRaid()) == true or level >= 60 and (boss or target.is_boss)
    end
    return (instance == "party" or instance == "scenario")
        and not state.warlock_contextual
        and targetEngaged("target", "targettarget")
end)

spec:RegisterStateExpr("warlock_short_pull", function()
    local classification = plain(Facade.UnitClassification("target"))
    return state.warlock_contextual
        and not (boss or target.is_boss)
        and (classification == "normal" or classification == "rare")
end)

do
    -- A delayed filler is evidence of pressure for five seconds. The client supplies the cast's time change.
    local fillers = {}
    for _, ranks in ipairs({ SHADOW_BOLT, SEARING_PAIN, INCINERATE }) do
        for _, id in ipairs(ranks) do
            fillers[id] = ranks
        end
    end
    local castGUID, spell, castTarget, originalEnd
    local pushedTarget, pushedUntil, boltDelay

    local function underMeleePressure(guid)
        if
            not guid
            or guid ~= plain(Facade.UnitGUID("target"))
            or not state.warlock_outdoors
            or not state.warlock_short_pull
        then
            return false
        end
        if
            plain(Facade.UnitAffectingCombat("player")) ~= true
            or plain(Facade.UnitAffectingCombat("target")) ~= true
            or plain(Facade.UnitIsUnit("targettarget", "player")) ~= true
        then
            return false
        end
        local _, upper = Facade.RangeLib("target")
        return type(upper) == "number" and upper <= 5
    end

    spec:RegisterUnitEvent("UNIT_SPELLCAST_START", "player", nil, function(_, _, guid, spellID)
        castGUID, spell, castTarget, originalEnd = nil, nil, nil, nil
        if not guid or not fillers[spellID] then
            return
        end
        castGUID, spell, castTarget = guid, spellID, plain(Facade.UnitGUID("target"))
        originalEnd = select(5, Facade.UnitCastingInfo("player"))
    end)
    spec:RegisterUnitEvent("UNIT_SPELLCAST_DELAYED", "player", nil, function(_, _, guid, spellID)
        if not castGUID or guid ~= castGUID or spellID ~= spell or not underMeleePressure(castTarget) then
            return
        end
        local finish = select(5, Facade.UnitCastingInfo("player"))
        local change
        if type(originalEnd) == "number" and type(finish) == "number" then
            change = (finish - originalEnd) / 1000
            if change <= 0 then
                return
            end
        end
        pushedTarget, pushedUntil = castTarget, Facade.GetTime() + 5
        boltDelay = fillers[spellID] == SHADOW_BOLT and change or 0
    end)
    spec:RegisterUnitEvent("UNIT_SPELLCAST_STOP", "player", nil, function(_, _, guid)
        if guid and guid == castGUID then
            castGUID = nil
        end
    end)
    local function reset()
        castGUID, pushedTarget = nil, nil
    end
    spec:RegisterEvent("PLAYER_ENTERING_WORLD", reset)
    spec:RegisterEvent("PLAYER_TARGET_CHANGED", reset)
    spec:RegisterEvent("PLAYER_REGEN_ENABLED", reset)
    spec:RegisterEvent("PLAYER_REGEN_DISABLED", reset)

    spec:RegisterStateExpr("warlock_recent_cast_pushback", function()
        return pushedTarget ~= nil and query_time < pushedUntil and underMeleePressure(pushedTarget)
    end)
    spec:RegisterStateExpr("warlock_recent_bolt_pushback", function()
        return state.warlock_recent_cast_pushback and boltDelay or 0
    end)
end

spec:RegisterStateExpr("warlock_engaged", function()
    local _, instance = Facade.IsInInstance()
    if plain(instance) == "party" then
        -- A manual swap can land on our Fear, Howl or Banish. Keep damage off that target while control lasts.
        return state.warlock_defensive_target
    end
    return state.warlock_pve_target and (state.warlock_outdoors or targetEngaged("target", "targettarget"))
end)

local plates, victims = {}, {}
for i = 1, 40 do
    local plate = "nameplate" .. i
    plates[i], victims[i] = plate, plate .. "target"
end

-- Rain of Fire's ground location stays under the player's control. Count only engaged enemies in its 30-yard reach.
local aoeCheckedAt, aoeCount
local function engagedInRainRange(unit, victim)
    if not hostileNPC(unit) or not targetEngaged(unit, victim) then
        return false
    end
    local _, upper = Facade.LibRangeCheck:GetRange(unit)
    upper = plain(upper)
    return type(upper) == "number" and upper <= 30
end

local function engagedRangedTargets(time)
    if aoeCheckedAt == time then
        return aoeCount
    end
    aoeCheckedAt, aoeCount = time, 0
    if not engagedInRainRange("target", "targettarget") then
        return 0
    end
    aoeCount = 1
    local first
    for i = 1, #plates do
        local unit = plates[i]
        if
            engagedInRainRange(unit, victims[i])
            and plain(Facade.UnitIsUnit(unit, "target")) == false
            and (not first or plain(Facade.UnitIsUnit(unit, first)) == false)
        then
            aoeCount = aoeCount + 1
            if first then
                break
            end
            first = unit
        end
    end
    return aoeCount
end

spec:RegisterStateExpr("warlock_aoe", function()
    return active_enemies >= 3 and state.warlock_pve_target and engagedRangedTargets(now) >= 3
end)

spec:RegisterStateExpr("warlock_cleave", function()
    return active_enemies >= 2 and state.warlock_pve_target and engagedRangedTargets(now) >= 2
end)

spec:RegisterStateExpr("warlock_dungeon_trash", function()
    local _, instance = Facade.IsInInstance()
    return combat > 0
        and plain(instance) == "party"
        and plain(Facade.IsInRaid()) == false
        and not (boss or target.is_boss)
        and state.warlock_engaged
end)

do
    local seenGUIDs = {}
    local checkedAt, count, selectedCount

    local function canCorrupt(unit, spell, guid, time)
        return plain(Facade.C_Spell.IsSpellInRange(spell, unit)) == true
            and (not guid or not Facade.DebuffBlocked("corruption", time, guid))
    end

    local function countCorruptionTargets(spell, time)
        if checkedAt == time then
            return
        end
        checkedAt, count = time, 0
        for guid in pairs(seenGUIDs) do
            seenGUIDs[guid] = nil
        end
        local selectedGUID = plain(Facade.UnitGUID("target"))
        selectedCount = canCorrupt("target", spell, selectedGUID, time) and 1 or 0
        local mayIncludeTarget = false
        for i = 1, #plates do
            local unit = plates[i]
            if hostileNPC(unit) and targetEngaged(unit, victims[i]) then
                local guid = plain(Facade.UnitGUID(unit))
                if (not guid or not seenGUIDs[guid]) and canCorrupt(unit, spell, guid, time) then
                    count = count + 1
                    local isTarget
                    if guid and selectedGUID then
                        isTarget = guid == selectedGUID
                    else
                        -- Under Map, each nameplate is one enemy. An unknown comparison cannot add the target twice.
                        isTarget = plain(Facade.UnitIsUnit("target", unit))
                    end
                    mayIncludeTarget = mayIncludeTarget or isTarget ~= false
                    if guid then
                        seenGUIDs[guid] = true
                    end
                end
            end
        end
        if not mayIncludeTarget then
            count = count + selectedCount
        end
    end

    spec:RegisterStateExpr("warlock_dungeon_corruption_targets", function()
        if not state.warlock_dungeon_trash or (moving and action.corruption.cast > 0) then
            return 0
        end
        local rank = knownRank(CORRUPTION)
        if rank == 0 then
            return 0
        end
        countCorruptionTargets(CORRUPTION[rank], now)
        -- A remembered control may belong to a different pull or overlap another. Subtracting each keeps
        -- the count conservative. The selected NPC was checked directly and is never subtracted.
        local dots = state.active_dot
        return max(selectedCount, count - dots.fear - dots.howl_of_terror - dots.banish)
    end)
end

-- A hardcast Bolt is optional even if the player is tabbing manually with nameplates hidden.
-- Other damage spells keep a Corruption in reserve when another engaged mob still needs it.
spec:RegisterStateExpr("warlock_dungeon_dot_budget", function()
    if not state.warlock_dungeon_trash or not action.corruption.known or action.corruption.disabled then
        return true
    end
    if state.this_action ~= "shadow_bolt" or buff.shadow_trance.up then
        local targets = state.warlock_dungeon_corruption_targets
        if targets <= 1 or state.active_dot.corruption >= targets then
            return true
        end
    end
    return mana.lo >= action[state.this_action].cost + action.corruption.cost
end)

spec:RegisterStateExpr("warlock_pet_tanking", function()
    return plain(Facade.UnitIsUnit("targettarget", "pet")) == true and Facade.PetAlive() == true
end)

local function canPrepare(sim, allowCorpse)
    if
        sim.combat > 0
        or Facade.TargetPullInFlight()
        or plain(Facade.UnitIsDeadOrGhost("player")) ~= false
        or plain(Facade.IsMounted()) ~= false
        or plain(Facade.UnitAffectingCombat("player")) ~= false
    then
        return false
    end
    local exists = plain(Facade.UnitExists("target"))
    return exists == false
        or exists == true
            and not sim.target.is_dummy
            and (plain(Facade.UnitIsPlayer("target")) == false or allowCorpse and plain(Facade.UnitIsDead("target")) == true)
end

spec:RegisterStateExpr("warlock_can_prepare", function()
    return canPrepare(state) and (contextualInstance() or plain(Facade.UnitExists("target")) == false)
end)

spec:RegisterStateExpr("warlock_can_recover", function()
    return not state.moving and canPrepare(state, true) and not buff.casting.up and not state.warlock_incapacitated
end)

-- Cannibalize is a self-channel. Its own usability flag alone doesn't identify a body within its 5-yard radius.
spec:RegisterStateExpr("warlock_cannibalize_corpse", function()
    if
        not state.warlock_can_recover
        or plain(Facade.UnitExists("target")) ~= true
        or plain(Facade.UnitIsDead("target")) ~= true
        or plain(Facade.UnitCanAttack("player", "target")) ~= true
        or not (target.creature_type == "humanoid" or target.is_undead)
        or plain(Facade.C_Spell.IsSpellUsable(20577)) ~= true
    then
        return false
    end
    -- Some self-casts give no spell-range answer. Accept a separately observed 5-yard upper bound in that case.
    local inRange = plain(Facade.C_Spell.IsSpellInRange(20577, "target"))
    if inRange ~= nil then
        return inRange == true
    end
    local _, upper = Facade.RangeLib("target")
    return type(upper) == "number" and upper <= 5
end)

-- Project health costs, shards and prep only inside the current recommendation.
spec:RegisterStateTable("warlock_forecast", {
    healthSpent = 0,
    summoned = false,
    funneled = false,
    madeHealthstone = false,
    shooting = false,
    attacking = false,
    shardsSpent = 0,
})

-- The Forever action bar uses these events between repeat shots, when no cast has to be current.
local autoRepeating = false
spec:RegisterEvent("START_AUTOREPEAT_SPELL", function()
    autoRepeating = true
end)
local function stopAutoRepeat()
    autoRepeating = false
end
spec:RegisterEvent("STOP_AUTOREPEAT_SPELL", stopAutoRepeat)
spec:RegisterEvent("PLAYER_ENTERING_WORLD", stopAutoRepeat)

spec:RegisterHook("reset_preauras", function()
    local forecast = warlock_forecast
    forecast.healthSpent, forecast.summoned, forecast.funneled = 0, false, false
    forecast.madeHealthstone = false
    forecast.attacking, forecast.shardsSpent = false, 0
    forecast.shooting = ranged.wand and (autoRepeating or plain(Facade.C_Spell.IsCurrentSpell(SHOOT)))
end)

spec:RegisterHook("runHandler", function(key)
    if warlock_forecast.shooting and action[key].gcd > 0 then
        warlock_forecast.shooting = false
    end
end)

spec:RegisterStateExpr("warlock_pet_on_target", function()
    return Facade.PetAlive() == true
        and (plain(Facade.UnitIsUnit("pettarget", "target")) == true or state.warlock_pet_tanking)
end)

spec:RegisterStateExpr("warlock_needs_healthstone", function()
    return not warlock_forecast.madeHealthstone and not state.has_healthstone
end)

spec:RegisterStateExpr("warlock_can_summon", function()
    return state.warlock_can_prepare
        and not warlock_forecast.summoned
        and Facade.PetAlive() == false
        and (buff.demonic_sacrifice.down or talent.demonic_pact.enabled)
end)

local function knows(ids)
    return function()
        return knownRank(ids) > 0
    end
end

local function byRank(values, ids)
    return function()
        return values[knownRank(ids)] or values[1]
    end
end

local function lifeTapCost(playerLevel, spirit)
    local rank = math.max(knownRank(LIFE_TAP), 1)
    local learnedLevel = LIFE_TAP_LEVEL[rank]
    local levelGain = math.min(math.max(playerLevel - learnedLevel, 0), 10)
    return LIFE_TAP_POINTS[rank] + levelGain + spirit
end

local function readableHealthAfter(cost)
    local fraction = Facade.PlayerHealthFraction()
    if fraction then
        return fraction - (state.warlock_forecast.healthSpent + cost) / state.health.max
    end
end

local function healthReservePercent()
    return state.combat > 0 and 55 or 40
end

local function canSpendHealth(cost, allowUnknown)
    local remaining = readableHealthAfter(cost)
    if remaining == nil then
        return allowUnknown
    end
    return remaining >= healthReservePercent() / 100
end

-- WoW can display this minimum with a curve even when current health is hidden.
local function lifeTapPlayerFloor()
    if state.warlock_forecast.funneled or plain(Facade.C_Spell.IsSpellUsable(LIFE_TAP[1])) ~= true then
        return nil
    end
    local maximum = Facade.PlayerHealthMaximum()
    local _, spirit = Facade.ObservedStat("UnitStat", 5)
    if not maximum or not spirit or spirit < 0 then
        return nil
    end
    local cost = lifeTapCost(state.level, spirit)
    return healthReservePercent() + 100 * (state.warlock_forecast.healthSpent + cost) / maximum
end

local function safeLifeTap(allowUnknown)
    local _, spirit = state.stat("UnitStat", 5)
    return not state.warlock_forecast.funneled and canSpendHealth(lifeTapCost(state.level, spirit), allowUnknown)
end

spec:RegisterStateExpr("warlock_life_tap_safe", function()
    return safeLifeTap(false)
end)

-- The pinned stationary rotation needs its normal mana recovery when live health is hidden.
spec:RegisterStateExpr("warlock_sustained_life_tap", function()
    return safeLifeTap(not moving)
end)

-- Forever effect 16666 inflicts 800 self-damage with variance 0.5, a 600–1000 roll before mitigation.
local DEMONIC_RUNE_MAX_DAMAGE = 1000
spec:RegisterStateExpr("warlock_sustained_demonic_rune", function()
    return canSpendHealth(DEMONIC_RUNE_MAX_DAMAGE, not moving)
end)

spec:RegisterHook("runHandler", function(key)
    if key == "demonic_rune" then
        warlock_forecast.healthSpent = warlock_forecast.healthSpent + DEMONIC_RUNE_MAX_DAMAGE
    end
end)

spec:RegisterStateExpr("warlock_health_low", function()
    local fraction = Facade.PlayerHealthFraction()
    return fraction ~= nil and fraction > 0 and fraction <= 0.65
end)

spec:RegisterStateExpr("warlock_restorative_filler", function()
    local remaining = readableHealthAfter(0)
    return state.warlock_recent_cast_pushback or remaining ~= nil and remaining > 0 and remaining <= 0.85
end)

local function spellInRange(ids, unit)
    local id = ids[knownRank(ids)]
    return id ~= nil and plain(Facade.C_Spell.IsSpellInRange(id, unit)) == true
end

-- The character sheet's min/max already include the ranged damage modifiers.
-- All three come from the same complete, plain observation of this loadout.
local function wandDPS()
    if state.ranged.wand and state.action.shoot.known then
        local speed, low, high = Facade.ObservedStat("UnitRangedDamage")
        if speed and speed > 0 and low > 0 and high >= low then
            return (low + high) / (2 * speed)
        end
    end
end

local function shadowBonusDamage()
    local power = Facade.ObservedStat("GetSpellBonusDamage", 6)
    if power and power >= 0 then
        return power
    end
end

local improvedDrainDamage = { 1.07, 1.13, 1.20 }
local function drainTicksWith(aura)
    return math.min(5, floor(aura.remains))
end

spec:RegisterStateExpr("warlock_leveling_drain", function()
    local rank = knownRank(DRAIN_LIFE)
    if rank == 0 or action.drain_life.disabled then
        return false
    elseif rank >= 3 then
        return true
    elseif not (ranged.wand and action.shoot.known and not action.shoot.disabled) then
        return state.warlock_restorative_filler
    end
    local wand, power = wandDPS(), shadowBonusDamage()
    if not wand or not power then
        return false
    end
    -- Forever spell effects 689 and 699: 10/14 damage per second, plus
    -- 10% of Shadow power per tick. The pin's Soul Siphon counts our three DoTs.
    local tick = ((rank == 1 and 10 or 14) + 0.1 * power)
        * (improvedDrainDamage[talent.improved_drains.rank] or 1)
        * (1 + 0.02 * talent.shadow_mastery.rank)
    local siphon = talent.soul_siphon.rank
    if siphon > 0 then
        local effectTicks = drainTicksWith(debuff.corruption)
            + drainTicksWith(debuff.bane_of_agony)
            + drainTicksWith(debuff.siphon_life)
        tick = tick * (1 + 0.04 * siphon * effectTicks / 5)
    end
    return tick > wand
end)

spec:RegisterStateExpr("warlock_can_tap_for_drain", function()
    return knownRank(DRAIN_LIFE) >= 3
        and warlock_forecast.healthSpent == 0
        and not action.drain_life.disabled
        and spellInRange(DRAIN_LIFE, "target")
end)

spec:RegisterStateExpr("warlock_drain_life_in_range", function()
    return spellInRange(DRAIN_LIFE, "target")
end)

spec:RegisterStateExpr("warlock_can_amplify_agony", function()
    return spellInRange(BANE_OF_AGONY, "target") and mana.lo >= action.bane_of_agony.cost
end)

do
    -- Forever SpellEffect: mean base hit, level learned, last scaling level, points per level and Shadow coefficient.
    local bolts = {
        { 13, 1, 5, 0.2, 0.486 },
        { 23, 6, 11, 0.3, 0.629 },
        { 40, 12, 17, 0.6, 0.800 },
        { 58, 20, 25, 0.8, 0.857 },
        { 78, 28, 33, 1.2, 0.857 },
        { 101, 36, 41, 1.2, 0.857 },
        { 141, 44, 49, 1.4, 0.857 },
        { 191, 52, 57, 1.6, 0.857 },
        { 251, 60, 65, 1.8, 0.857 },
        { 268, 60, 65, 1.9, 0.857 },
    }
    spec:RegisterStateExpr("warlock_wand_over_bolt", function()
        local delay = state.warlock_recent_bolt_pushback
        if delay <= 0 then
            return false
        end
        -- Preserve procs and damage windows that an out-of-combat weapon/stat snapshot cannot price.
        if
            buff.shadow_trance.up
            or buff.revelation.up
            or buff.burning_shadow.up
            or buff.master_demonologist.up
            or buff.shadow_and_flame_shadow.up
            or buff.blood_fury.up
            or buff.berserking.up
            or buff.eureka.up
            or debuff.shadow_vulnerability.up
            or debuff.curse_of_the_elements.up
        then
            return false
        end
        local wand, power = wandDPS(), shadowBonusDamage()
        local critChance = Facade.ObservedStat("GetSpellCritChance")
        local row = bolts[knownRank(SHADOW_BOLT)]
        if not wand or not power or not critChance or critChance < 0 or critChance > 100 or not row then
            return false
        end
        local base, learned, cap, perLevel, coefficient = unpack(row)
        local damage = base + max(0, min(level, cap) - learned) * perLevel + power * coefficient
        damage = damage * (1 + 0.02 * talent.shadow_mastery.rank)
        damage = damage * (1 + critChance / 100 * (0.5 + 0.1 * talent.ruin.rank))
        -- Compare nominal throughput if the next Bolt loses as much time as the last one. Resists are unknown.
        return wand * max(gcd.max, action.shadow_bolt.cast + delay) > damage
    end)
end

-- Damage racials are self-casts. Require a learned filler we can actually cast on this target.
spec:RegisterStateExpr("warlock_racial_cast_window", function()
    return not state.moving
        and not state.warlock_incapacitated
        and not state.warlock_wanding
        and (state.warlock_pvp_target or targetEngaged("target", "targettarget"))
        and spellInRange(SHADOW_BOLT, "target")
        and mana.lo >= 2 * action.shadow_bolt.cost
end)

spec:RegisterStateExpr("warlock_eureka_setup", function()
    if action.rain_of_fire.known and state.warlock_aoe and mana.lo >= action.rain_of_fire.cost then
        return true
    end
    return state.spec.destruction
        and action.incinerate.known
        and action.immolate.known
        and not action.immolate.executing
        and debuff.immolate.remains <= action.immolate.cast
        and mana.lo >= action.immolate.cost
        and spellInRange(IMMOLATE, "target")
end)

spec:RegisterStateExpr("warlock_shard_target", function()
    if not state.warlock_pve_target or not targetEngaged("target", "targettarget") then
        return false
    end
    local targetLevel = plain(Facade.UnitLevel("target"))
    return type(targetLevel) == "number"
        and targetLevel > 0
        and plain(Facade.UnitIsTrivial("target")) == false
        and spellInRange(DRAIN_SOUL, "target")
end)

spec:RegisterStateExpr("warlock_target_low", function()
    local fraction = Facade.TargetHealthFraction()
    return fraction ~= nil and fraction > 0 and fraction <= 0.25
end)

spec:RegisterStateExpr("warlock_leveling_agony", function()
    return level >= 10
        and level < 60
        and state.warlock_outdoors
        and plain(Facade.UnitIsTrivial("target")) == false
        and mana.lo >= action.bane_of_agony.cost
end)

do
    local drainRanks = {}
    for _, id in ipairs(DRAIN_SOUL) do
        drainRanks[id] = true
    end
    local sentCast, channelCast, targetGUID, endMS, startingShards
    local function clearFinish()
        channelCast, targetGUID, endMS, startingShards = nil, nil, nil, nil
    end
    local function resetTarget()
        sentCast = nil
        clearFinish()
    end

    spec:RegisterUnitEvent("UNIT_SPELLCAST_SENT", "player", nil, function(_, _, _, guid, spellID)
        sentCast = drainRanks[spellID] and guid or nil
    end)
    spec:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_START", "player", nil, function(_, _, guid, spellID)
        local sentTarget = guid and guid == sentCast and plain(state.cast_target)
        resetTarget()
        if drainRanks[spellID] and sentTarget and sentTarget == plain(Facade.UnitGUID("target")) then
            targetGUID, channelCast = sentTarget, guid
            startingShards = GetItemCount(SOUL_SHARD)
            endMS = select(5, Facade.UnitChannelInfo("player"))
        end
    end)
    spec:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_UPDATE", "player", nil, function(_, _, guid)
        if guid and guid == channelCast then
            endMS = select(5, Facade.UnitChannelInfo("player"))
        end
    end)
    spec:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_STOP", "player", nil, function(_, _, guid)
        if guid and guid == channelCast and (type(endMS) ~= "number" or Facade.GetTime() * 1000 < endMS) then
            clearFinish()
        end
    end)
    spec:RegisterUnitEvent("UNIT_SPELLCAST_INTERRUPTED", "player", nil, function(_, _, guid)
        if guid and guid == channelCast then
            clearFinish()
        end
    end)
    spec:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player", nil, function(_, _, _, spellID)
        if not drainRanks[spellID] then
            clearFinish()
        end
    end)
    spec:RegisterEvent("BAG_UPDATE_DELAYED", function()
        if targetGUID and GetItemCount(SOUL_SHARD) ~= startingShards then
            clearFinish()
        end
    end)
    spec:RegisterEvent("PLAYER_TARGET_CHANGED", resetTarget)
    spec:RegisterEvent("PLAYER_STARTED_MOVING", clearFinish)
    spec:RegisterEvent("START_AUTOREPEAT_SPELL", clearFinish)
    spec:RegisterEvent("PLAYER_REGEN_ENABLED", resetTarget)
    spec:RegisterEvent("PLAYER_ENTERING_WORLD", resetTarget)

    -- Continue a finishing drain on its original target until a shard arrives or the player changes course.
    spec:RegisterStateExpr("warlock_continue_drain_soul", function()
        return targetGUID ~= nil
            and type(endMS) == "number"
            and targetGUID == plain(Facade.UnitGUID("target"))
            and GetItemCount(SOUL_SHARD) == startingShards
    end)
end

-- Older custom packs use this condition for a shard finish in the normal recommendation queue.
spec:RegisterStateExpr("warlock_shard_window", function()
    return state.warlock_shard_target and (state.warlock_target_low or state.warlock_continue_drain_soul)
end)

spec:RegisterStateExpr("warlock_wanding", function()
    return ranged.wand
        and not state.moving
        and warlock_forecast.shooting == true
        and plain(Facade.C_Spell.IsSpellInRange(SHOOT, "target")) == true
end)

-- Leave time for a scheduled debuff refresh when the filler would overlap it. Shoot uses one wand interval.
-- The direct fallback checks the same window so stopping the wand cannot replace the refresh with a Bolt.
spec:RegisterStateExpr("warlock_filler_fits", function()
    if not state.selection or not ranged.wand or state.delay + state.execute_time <= state.selection_time then
        return true
    end
    local spell = state.selected_action
    local aura = spell == "searing_pain" and "demonic_brand" or spell
    return not spec.auras[aura]
        or not debuff[aura].up
        or not action.shoot.known
        or action.shoot.disabled
        or mana.lo < action[spell].cost
end)

-- The same, less Cataclysm's cut (DB2 17778 effect 0: aura 108 misc 14, a cost percent).
local function cataclysmic(values, ids)
    return function()
        local r = talent.cataclysm.rank
        return (values[knownRank(ids)] or values[1]) * (1 - (CATACLYSM[min(r, 3)] or 0))
    end
end

-- Doomcaller's Attire (AQ, set 499, db.json setId; sim/warlock/item_sets.go): five pieces; the 3-piece 26116 (Immolate's
-- damage) and the 5-piece 26117 (Shadow Bolt -15% mana, a percent modifier added to Cataclysm's: DB2 effect 702131).
local DOOMCALLER = { 21334, 21335, 21336, 21337, 21338 }
spec:RegisterGear("doomcaller", unpack(DOOMCALLER))
spec:RegisterSetBonus("doomcaller_3pc", 26116)
spec:RegisterSetBonus("doomcaller_5pc", 26117)

-- Shadow Bolt's mana: Cataclysm's cut and the Doomcaller 5-piece's.
local function boltCost()
    return function()
        local cut = (CATACLYSM[min(talent.cataclysm.rank, 3)] or 0) + (set_bonus.doomcaller_5pc > 0 and 0.15 or 0)
        return (SHADOW_BOLT_COST[knownRank(SHADOW_BOLT)] or SHADOW_BOLT_COST[1]) * (1 - cut)
    end
end

-- A cast time less Bane's 0.1 s a rank (DB2 17788 effect 0: aura 107 misc 10 on Shadow Bolt, Immolate and Incinerate),
-- hasted. `base`: a number, or a table by rank of `ids`. The reads are arguments: a field function's caller passes its
-- own `talent` and `haste` (Hekili setfenv's only the field function itself, never a closure it calls).
local function banedTime(base, ids, bane, h)
    local b = ids and (base[knownRank(ids)] or base[1]) or base
    return (b - 0.1 * bane) * h
end
local function baned(base, ids)
    return function()
        return banedTime(base, ids, talent.bane.rank, haste)
    end
end

-- IsUsable passes the simulation and its ability. The belief calls without them when checking the mana cost ladder.
-- An effective cast time of zero permits a mobile instant. Channels always require the player to stand still.
local function castUsable(sim, ability, locked, reason)
    if locked then
        return false, reason
    end
    if ability and sim.warlock_incapacitated then
        return false, "unable to cast under loss of control"
    end
    if ability and sim.moving and (ability.channeled or ability.cast > 0) then
        return false, "requires standing still"
    end
    return true
end

local function unlocked(school)
    if school == "fire" then
        return function(sim, ability)
            return castUsable(sim, ability, locked_out_fire, "fire locked out")
        end
    end
    return function(sim, ability)
        return castUsable(sim, ability, locked_out_shadow, "shadow locked out")
    end
end

local function remainingShards(forecast)
    local spent = forecast and forecast.shardsSpent or 0
    return math.max(0, GetItemCount(SOUL_SHARD) - spent)
end

local function spendShard(forecast)
    forecast.shardsSpent = (forecast.shardsSpent or 0) + 1
end

-- The simulator passes its state for forecast costs. The live belief checks only the bag count for its cost ladder.
local function sharded(fire, waived)
    return function(sim, ability)
        if remainingShards(sim and sim.warlock_forecast) < 1 and not (waived and buff[waived].up) then
            return false, "no soul shard"
        end
        if fire then
            return castUsable(sim, ability, locked_out_fire, "fire locked out")
        end
        return castUsable(sim, ability, locked_out_shadow, "shadow locked out")
    end
end

-- The five-second rule (C3): spirit and mp5 regen per second, the declared starting point the out-of-combat read and
-- the in-combat calibration replace: wowsims's logs at 60 (re-pin ab0f00e4fc: the five Orc builds on their own gear,
-- Spirit 170, 1.2 a 0.1 s tick inside the rule, the spirit part 6.25 + 170 / 8 = 27.5; Shadow Brand's Spirit 179 gives
-- 28.6). UNMEASURED in game.
-- Fel Energy (the Voidwalker sacrifice, aura 18792, DB2 aura 21: 2 every 4000 ms; wowsims talents_demonology.go:168-185):
-- 2% of max mana every 4 s while it is up, the tick times counted from its application.
-- Soul Harvest (437032, 2 ranks; its buff 1242853, 10 s: aura 110 regen +100% and aura 134 100% while casting, both
-- scaled 50/100% by rank, wowsims talents_affliction.go applySoulHarvest): the spirit part x (1 + 0.5 x rank) and that
-- share while casting; the belief opens it at our kill (the "kill" reaction, below).
spec:RegisterResource(
    Enum.PowerType.Mana,
    {
        soul_harvest = {
            aura = "soul_harvest",
            spirit = function()
                return 1 + 0.5 * talent.soul_harvest.rank
            end,
            share = function()
                return 0.5 * talent.soul_harvest.rank
            end,
        },
        fel_energy = {
            aura = "fel_energy",

            last = function()
                local app = state.buff.fel_energy.applied
                return app + 4 * floor((state.query_time - app) / 4)
            end,

            interval = 4,
            value = function()
                local max = mana and mana.max
                return type(max) == "number" and 0.02 * max or 0 -- inert before the first read
            end,
        },
    },
    nil,
    {
        fsr = { spirit = 27.5, mp5 = 12 },
        base = 1373, -- a fraction cost is of base mana (wowsims's ExtraClassBaseStats, level 60; Spec.lua)
        rest = "max", -- mana rests full out of combat
    }
)

-- Soul Shards stay live in the bags. The forecast only spends confirmed shards and never assumes a refund or gain.
local function shardCount()
    return remainingShards(warlock_forecast)
end
spec:RegisterStateExpr("soul_shards", shardCount)
spec:RegisterStateExpr("warlock_shard_count", shardCount)

-- The Curses and the Banes: one of each per Warlock per target (wowsims warlock.go deactivateOtherCurses/Banes).
local CURSES =
    { "curse_of_the_elements", "curse_of_recklessness", "curse_of_weakness", "curse_of_tongues", "curse_of_exhaustion" }
local BANES = { "bane_of_agony", "bane_of_doom" }

-- The Demonic Sacrifice effect each demon leaves (the demons' creature IDs: the summons' effect 0, DB2).
local SACRIFICE = {
    imp = "burning_shadow",
    voidwalker = "fel_energy",
    succubus = "touch_of_fire",
    incubus = "touch_of_fire",
    felhunter = "fel_stamina",
}
local SACRIFICES = { "burning_shadow", "fel_stamina", "touch_of_fire", "fel_energy" }
local DEMONS = { "imp", "voidwalker", "succubus", "incubus", "felhunter" }

-- The demon out in the simulation's `pet` (nil: none, or the belief's `now` context, which has no `pet`).
local function demonOut(p)
    for i = 1, p and #DEMONS or 0 do
        if p[DEMONS[i]].up then
            return DEMONS[i]
        end
    end
end

spec:RegisterPets({
    imp = { id = 416, spell = "summon_imp", duration = 3600 },
    voidwalker = { id = 1860, spell = "summon_voidwalker", duration = 3600 },
    succubus = { id = 1863, spell = "summon_succubus", duration = 3600 },
    incubus = { id = 185317, spell = "summon_incubus", duration = 3600 },
    felhunter = { id = 417, spell = "summon_felhunter", duration = 3600 },
})

local function corruptionDuration()
    return CORRUPTION_DURATION[knownRank(CORRUPTION)] or 18
end

spec:RegisterAuras({
    -- The target's (unreadable in combat), modelled from our casts.
    corruption = {
        id = 172,
        copy = rest(CORRUPTION),
        duration = corruptionDuration,
        max_stack = 1,
    },
    immolate = { id = 348, copy = rest(IMMOLATE), duration = 15, max_stack = 1 },
    bane_of_agony = { id = 980, copy = rest(BANE_OF_AGONY), duration = 24, max_stack = 1 },
    bane_of_doom = { id = 603, duration = 60, max_stack = 1 },
    curse_of_the_elements = { id = 440892, copy = rest(CURSE_OF_THE_ELEMENTS), duration = 300, max_stack = 1 },
    curse_of_recklessness = { id = 704, copy = rest(CURSE_OF_RECKLESSNESS), duration = 120, max_stack = 1 },
    curse_of_weakness = { id = 702, copy = rest(CURSE_OF_WEAKNESS), duration = 120, max_stack = 1 },
    siphon_life = { id = 18265, copy = rest(SIPHON_LIFE), duration = 30, max_stack = 1 },
    -- the channel's debuff: while it runs, our Corruption, Siphon Life and Bane of Agony on the target also tick on the
    -- half points of their own grid (wowsims wrack.go); no pack reads a tick, so nothing here models them
    wrack = { id = 1316697, duration = 6, max_stack = 1 },
    -- Searing Pain's brand (Demonic Brand 1293695): 10 s, 2 charges a rank (wowsims's curve; its logs land 6 at 3/3).
    -- shortcut: the demon's attacks spend the charges (unseen); the model keeps them all for the 10 s.
    demonic_brand = { id = 1293696, duration = 10, max_stack = 6 },
    -- Improved Shadow Bolt's (a Shadow Bolt crit's: the belief's own crit, Shadow Bolt's `onCrit`).
    shadow_vulnerability = { id = 17794, duration = 12, max_stack = 1, reapplies = true },

    -- Bane of Havoc's (1225228, 300 s; wowsims bane_of_havoc.go): one target at a time, never the main one (the pack's
    -- other_target=1 line, option D).
    bane_of_havoc = { id = 1225228, copy = { 1324473 }, duration = 300, max_stack = 1 }, -- 1324473: the client's buff

    -- The player's. The procs (their rolls unseen; the player aura walk reads them where plain, in combat the glow of
    -- the spell they light: `overlay`, needs in-game check): Nightfall's next Shadow Bolt instant; Decimation's
    -- faster Soul Fire with no shard (below 35% target health).
    shadow_trance = { id = 17941, duration = 10, max_stack = 1, overlay = 686, reapplies = true },
    decimation = { id = 440873, duration = 10, max_stack = 1, overlay = 6353, reapplies = true },
    amplify_curse = { id = 18288, duration = 30, max_stack = 1 },
    -- The Doomcaller's Attire bonuses' hidden auras: tracked so set_bonus.doomcaller_* reads them.
    doomcaller_3pc = { id = 26116, duration = 3600, max_stack = 1 },
    doomcaller_5pc = { id = 26117, duration = 3600, max_stack = 1 },
    -- The weapon enchant 8217's proc (wowsims enchants.go revelationBuffs; each class has its own id): the next
    -- Shadow Bolt's crit chance +100%, one charge. A random proc: read, never predicted.
    revelation = { id = 1323392, duration = 15, max_stack = 1, reapplies = true },
    -- Shadow and Flame's (Conflagrate: the Shadow buff, Shadowburn: the Fire buff; wowsims talents_destruction.go; its
    -- names.json calls the first plain `shadow`).
    shadow_and_flame_shadow = { id = 1293816, duration = 20, max_stack = 1 },
    shadow_and_flame_fire = { id = 426311, duration = 20, max_stack = 1 },
    -- Soul Harvest's kill buff (10 s, regen +100% at 2/2): opened at our kill (the "kill" reaction, below).
    soul_harvest = { id = 1242853, copy = { 437032 }, duration = 10, max_stack = 1, reapplies = true }, -- 437032: the talent's, which the Cooldown Manager links
    -- Demonology and armor auras are read from the player aura walk where plain.
    fel_domination = { id = 18708, duration = 15, max_stack = 1 },
    soul_link = { id = 19028, copy = 25228, duration = 3600, max_stack = 1 },
    demonic_knowledge = { id = 412732, duration = 3600, max_stack = 1 },
    master_demonologist = { id = 23785, duration = 3600, max_stack = 1 }, -- one id for the four demons' effects
    demon_armor = { id = 11735, copy = { 706, 1086, 11733, 11734 }, duration = 1800, max_stack = 1 },
    blood_pact = { id = 11767, duration = 3600, max_stack = 1 },
    -- The channels' own auras (the kit models the channels: `channeled`).
    hellfire_channel = { id = 11684, duration = 15, max_stack = 1 },
    rain_of_fire_channel = { id = 11678, duration = 8, max_stack = 1 },
    drain_soul_channel = { id = 11675, duration = 15, max_stack = 1 },
    drain_life_channel = { id = 11700, duration = 5, max_stack = 1 },
    shoot = { id = SHOOT, duration = 1.2, max_stack = 1 },
    -- Demonic Sacrifice's effects (2 h; wowsims: until a summon cancels it).
    burning_shadow = { id = 18789, duration = 7200, max_stack = 1 },
    fel_stamina = { id = 18790, duration = 7200, max_stack = 1 },
    touch_of_fire = { id = 18791, duration = 7200, max_stack = 1 },
    fel_energy = { id = 18792, duration = 7200, max_stack = 1 },
    demonic_sacrifice = {
        alias = SACRIFICES,
        aliasMode = "first",
        aliasType = "buff",
        duration = 7200,
    },
})

-- The coverage lane's auras, each on the ID the Cooldown Manager links (CooldownViewer.lua build); durations from the
-- pin's spell rows at the top rank. The target's Fear and Howl of Terror use observed aura evidence in live decisions.
spec:RegisterAuras({
    fear = { id = 1324448, copy = { 1324451, 1324453 }, duration = 20, max_stack = 1 }, -- the client's ranks
    howl_of_terror = { id = 5484, copy = { 17928 }, duration = 15, max_stack = 1 },
    banish = { id = 1324462, copy = { 1324463 }, duration = 30, max_stack = 1 },
    death_coil = { id = 1324459, duration = 3, max_stack = 1 }, -- the horror
    subjugate_demon = { id = 1324468, duration = 300, max_stack = 1 },
    -- Conflagrate's daze; L451: proc per the spell text at the pin (wowsims ab0f00e4fc talents_destruction.go
    -- applyAftermath: "Conflagrate's chance to daze")
    aftermath = { id = 18118, copy = { 18119 }, duration = 5, max_stack = 1, reapplies = true },
    curse_of_tongues = { id = 1714, copy = { 11719 }, duration = 30, max_stack = 1 },
    curse_of_exhaustion = { id = 18223, duration = 12, max_stack = 1 },
    shadow_ward = { id = 6229, copy = { 11739, 11740, 28610 }, duration = 30, max_stack = 1 },
    demon_skin = { id = 687, copy = { 696 }, duration = 1800, max_stack = 1 },
    detect_invisibility = { id = 132, copy = { 2970, 11743 }, duration = 600, max_stack = 1 },
})

-- A DoT's or Curse's `now` and `handler`: its debuff on the target, the others of its group (`group`: a Curse's or a
-- Bane's) removed, Amplify Curse spent (`amplified`: Bane of Agony and Curse of Weakness, DB2 18288 effect 0's mask;
-- wowsims: spent at the cast). `duration`: the debuff's when its aura's is a function (a `now` must pass it: the belief
-- writes nothing for a function duration, Families/Now.lua).
local function lands(key, group, amplified, duration)
    return function()
        for i = 1, group and #group or 0 do
            if group[i] ~= key then
                removeDebuff("target", group[i])
            end
        end
        applyDebuff("target", key, duration and duration())
        if amplified then
            removeBuff("amplify_curse")
        end
    end
end

-- Shadow Bolt and Searing Pain can proc Decimation below 35%. When target health is hidden,
-- the Soul Fire glow is the signal for the proc.
local function targetInDecimationRange()
    local fraction = Facade.TargetHealthFraction()
    return fraction ~= nil and fraction > 0 and fraction < 0.35
end

-- Shadow Bolt's: Shadow Trance spent by an instant cast (wowsims talents_affliction.go), and Revelation's charge by
-- any cast (wowsims enchants.go: the next cast the crit modifier reaches).
-- The belief's `instant` and the simulation's `hardcast` distinguish the next instant Bolt from a hardcast
-- already in progress when Shadow Trance appeared.
-- The simulated cast also applies Shadow Vulnerability for Revelation's guaranteed crit.
-- Live crits apply the vulnerability through `onCrit`.
local function bolted(sim)
    if sim then
        return function()
            if not state.hardcast and buff.shadow_trance.up then
                removeBuff("shadow_trance")
            end
            if buff.revelation.up then
                removeBuff("revelation")
                if talent.improved_shadow_bolt.rank > 0 then
                    applyDebuff("target", "shadow_vulnerability")
                end
            end
            if talent.decimation.rank > 0 and targetInDecimationRange() then
                applyBuff("decimation")
            end
        end
    end
    return function()
        if instant and buff.shadow_trance.up then
            removeBuff("shadow_trance")
        end
        if buff.revelation.up then
            removeBuff("revelation")
        end
    end
end

-- Shadow Bolt's `onCrit` (the belief's own crit, Families/Now.lua): Improved Shadow Bolt's Shadow Vulnerability on the
-- target (DB2 17793; wowsims's logs: 17794 for 12 s after a crit), the only way the belief sees it.
local function vulnerable()
    return function()
        if talent.improved_shadow_bolt.rank > 0 then
            applyDebuff("target", "shadow_vulnerability")
        end
    end
end

-- Searing Pain's: Demonic Brand's charges on the target, 2 a rank.
-- `sim`: also Decimation at a target under 35%, as Shadow Bolt's (`bolted`).
local function branded(sim)
    if sim then
        return function()
            local r = talent.demonic_brand.rank
            if r > 0 then
                applyDebuff("target", "demonic_brand", nil, 2 * min(r, 3))
            end
            if talent.decimation.rank > 0 and targetInDecimationRange() then
                applyBuff("decimation")
            end
        end
    end
    return function()
        local r = talent.demonic_brand.rank
        if r > 0 then
            applyDebuff("target", "demonic_brand", nil, 2 * min(r, 3))
        end
    end
end

-- Conflagrate's: our Immolate consumed, unless Shadow and Flame keeps it (20% a rank, wowsims's curve); and with the
-- talent its Shadow damage buff.
-- shortcut: the roll is unseen; below 5/5 the Immolate is taken as consumed (an early recast at worst).
local function conflagrated()
    return function()
        if talent.shadow_and_flame.rank < 5 then
            removeDebuff("target", "immolate")
        end
        if talent.shadow_and_flame.rank > 0 then
            applyBuff("shadow_and_flame_shadow")
        end
    end
end

-- Shadowburn's: with Shadow and Flame its Fire damage buff (the shard refund is unmodelled).
local function burned(predicted)
    return function()
        if predicted then
            spendShard(warlock_forecast)
        end
        if talent.shadow_and_flame.rank > 0 then
            applyBuff("shadow_and_flame_fire")
        end
    end
end

-- Life Tap's simulated health cost matters for the next Tap in the same prediction window.
local function tapped(predicted)
    return function()
        local _, spirit = stat("UnitStat", 5)
        local amount = lifeTapCost(level, spirit)
        if predicted then
            warlock_forecast.healthSpent = (warlock_forecast.healthSpent or 0) + amount
        end
        gain(amount * (1 + 0.1 * talent.improved_life_tap.rank), "mana")
    end
end

-- A summon's: the demon (the belief models the pet unit up until its first observation; in the simulation the demon
-- out is dismissed first, the same demon included: wowsims summon.go), and Demonic Sacrifice's effect cancelled (any
-- demon's without Demonic Pact, the sacrificed demon's own with it).
local function summons(key, predicted, shard)
    return function()
        removeBuff("fel_domination") -- the next summon spends it (wowsims talents_demonology.go applyFelDomination)
        if buff.soul_link.up then
            removeBuff("soul_link")
        end
        local out = demonOut(pet) -- nil in the belief's `now` context (no `pet`)
        if out then
            dismissPet(out)
        end
        summonPet(key)
        if predicted then
            warlock_forecast.summoned = true
            if shard then
                spendShard(warlock_forecast)
            end
        end
        local pact = talent.demonic_pact.enabled
        for i = 1, #SACRIFICES do
            if not pact or SACRIFICES[i] == SACRIFICE[key] then
                removeBuff(SACRIFICES[i])
            end
        end
    end
end

-- The summons' cost cuts: Master Summoner's -20% a rank and Fel Domination's -50% while its buff is up, each a cost
-- modifier on the whole price, multiplied as wowsims does (spell_mod.go:505; L1793 item 1). Imp, Voidwalker, Succubus,
-- Incubus and Felhunter.
spec:RegisterCostMod({ talent = "master_summoner", pct = { -0.2, -0.4 }, spells = { 688, 697, 712, 713, 691 } })
spec:RegisterCostMod({ aura = "fel_domination", pct = -0.5, spells = { 688, 697, 712, 713, 691 } })

-- A summon: 10 s, -2 s and -20% cost a rank of Master Summoner (wowsims's curve; DB2 18709 mask: the five summons),
-- and Fel Domination's -5.5 s and -50% while its buff is up (DB2 18708 effects 0, 1, the same mask); unhasted; `cost` a fraction of base mana (PowerCostPct), `shard` its Soul Shard.
local function summon(key, id, cost, shard)
    return {
        id = id,
        cast = function()
            return max(0, 10 - 2 * talent.master_summoner.rank - (buff.fel_domination.up and 5.5 or 0))
        end,
        cooldown = 0,
        gcd = "spell",

        -- Master Summoner's and Fel Domination's cuts are the cost modifiers below, on the rounded whole
        spend = cost,
        spendType = "mana",
        spendBase = true, -- the 1 (100%) a fraction too

        startsCombat = false,
        known = knows({ id }),
        usable = shard and sharded() or unlocked("shadow"),

        now = summons(key),
        handler = summons(key, true, shard),
    }
end

-- Demonic Sacrifice's: the demon out dismissed, every effect ended, the sacrificed demon's own up (wowsims
-- talents_demonology.go). The belief's `now` has no demon key: its dismissal is of the pet unit (any key) and the new
-- effect is the player aura walk's.
local function sacrifices()
    return function()
        local key = demonOut(pet)
        if buff.soul_link.up then
            removeBuff("soul_link")
        end
        for i = 1, #SACRIFICES do
            removeBuff(SACRIFICES[i])
        end
        if key then
            applyBuff(SACRIFICE[key])
        end
        dismissPet(key or "demon")
    end
end

-- Approximate the first shot with one wand interval. The wind-up and the remaining weapon timer aren't observed.
local function wandDuration(speed)
    return speed and speed > 0 and speed or 1.2
end

local function wandSpeed()
    return wandDuration(stat("UnitRangedDamage"))
end

local function shot(predicted)
    return function()
        applyDebuff("target", "shoot", wandDuration(stat("UnitRangedDamage")))
        if predicted then
            warlock_forecast.shooting = true
        end
    end
end

local function drainInterruptAction()
    if combat > 0 and state.toggle.defensives and state.warlock_outdoors and action.health_funnel.known then
        return "health_funnel"
    end
end

spec:RegisterAbilities({
    shadow_bolt = {
        id = 686,
        expects = "travel",
        velocity = 20,
        school = "shadow",
        copy = rest(SHADOW_BOLT),
        cast = function()
            if buff.shadow_trance.up then
                return 0 -- DB2 17941: -100% cast time on Shadow Bolt
            end
            return banedTime(SHADOW_BOLT_CAST, SHADOW_BOLT, talent.bane.rank, haste)
        end,
        cooldown = 0,
        gcd = "spell",

        spend = boltCost(),
        spendType = "mana",

        startsCombat = true,
        known = knows(SHADOW_BOLT),
        usable = unlocked("shadow"),

        now = bolted(false),
        handler = bolted(true),
        onCrit = vulnerable(),
    },

    immolate = {
        id = 348,
        copy = rest(IMMOLATE),
        cast = baned(2),
        cooldown = 0,
        gcd = "spell",

        spend = cataclysmic(IMMOLATE_COST, IMMOLATE),
        spendType = "mana",

        startsCombat = true,
        known = knows(IMMOLATE),
        usable = unlocked("fire"),
        missable = true,

        now = lands("immolate"),
        handler = lands("immolate"),
    },

    -- 2 s, -0.4 s a rank of Improved Corruption (wowsims's curve; DB2 17810 mask: Corruption); wowsims's logs: 0.8 s at
    -- 3/5, 0.4 s at 4/5.
    corruption = {
        id = 172,
        copy = rest(CORRUPTION),
        cast = function()
            return max(0, 2 - 0.4 * talent.improved_corruption.rank) * haste
        end,
        debuffApplication = "corruption",
        cooldown = 0,
        gcd = "spell",

        spend = byRank(CORRUPTION_COST, CORRUPTION),
        spendType = "mana",

        startsCombat = true,
        known = knows(CORRUPTION),
        usable = unlocked("shadow"),
        missable = true,

        now = lands("corruption", nil, nil, corruptionDuration),
        handler = lands("corruption", nil, nil, corruptionDuration),
    },

    bane_of_agony = {
        id = 980,
        debuffApplication = "bane_of_agony",
        copy = rest(BANE_OF_AGONY),
        cast = 0,
        cooldown = 0,
        gcd = "spell",

        spend = byRank(BANE_OF_AGONY_COST, BANE_OF_AGONY),
        spendType = "mana",

        startsCombat = true,
        known = knows(BANE_OF_AGONY),
        usable = unlocked("shadow"),
        missable = true,

        now = lands("bane_of_agony", BANES, true),
        handler = lands("bane_of_agony", BANES, true),
    },

    -- One hit at the end of its minute; 60 s cooldown (DB2 RecoveryTime).
    bane_of_doom = {
        id = 603,
        debuffApplication = "bane_of_doom",
        cast = 0,
        cooldown = 60,
        gcd = "spell",

        spend = 300,
        spendType = "mana",

        startsCombat = true,
        known = knows({ 603 }),
        usable = unlocked("shadow"),
        missable = true,

        now = lands("bane_of_doom", BANES),
        handler = lands("bane_of_doom", BANES),
    },

    -- Bane of Havoc (the Destruction talent's spell; wowsims bane_of_havoc.go): 5% of base mana, a Bane (it takes our
    -- other Bane off its target). The pack casts it on another target only (other_target=1: Recommend Target Swaps).
    -- shortcut: Agony and Doom do not take Havoc off their target here (wowsims's deactivateOtherBanes does); add
    -- bane_of_havoc to BANES if a pack ever casts a Bane on the Havoc target.
    bane_of_havoc = {
        id = 1225228,
        expects = "debuff", -- a dummy aura, no damage (DB2, wowsims): its ticket takes its own avoid only
        cast = 0,
        cooldown = 0,
        gcd = "spell", -- wowsims e4ef929e54: the spell row's GCD 1500, category 133 (ledger OD2: confirm in game)

        spend = 0.05,
        spendType = "mana",

        startsCombat = true,
        known = knows({ 1225228 }),
        usable = function(sim, ability)
            return not (ability and sim.warlock_hard_controlled), "unable to act under loss of control"
        end,
        missable = true,

        now = lands("bane_of_havoc", BANES),
        handler = lands("bane_of_havoc", BANES),
    },

    curse_of_the_elements = {
        id = 440892,
        expects = "debuff", -- no damage (DB2, wowsims): its ticket takes its own avoid only
        copy = rest(CURSE_OF_THE_ELEMENTS),
        cast = 0,
        cooldown = 0,
        gcd = "spell",

        spend = byRank(CURSE_OF_THE_ELEMENTS_COST, CURSE_OF_THE_ELEMENTS),
        spendType = "mana",

        startsCombat = true,
        known = knows(CURSE_OF_THE_ELEMENTS),
        usable = unlocked("shadow"),
        missable = true,

        now = lands("curse_of_the_elements", CURSES),
        handler = lands("curse_of_the_elements", CURSES),
    },

    curse_of_recklessness = {
        id = 704,
        expects = "debuff", -- no damage (DB2, wowsims): its ticket takes its own avoid only
        copy = rest(CURSE_OF_RECKLESSNESS),
        cast = 0,
        cooldown = 0,
        gcd = "spell",

        spend = byRank(CURSE_OF_RECKLESSNESS_COST, CURSE_OF_RECKLESSNESS),
        spendType = "mana",

        startsCombat = true,
        known = knows(CURSE_OF_RECKLESSNESS),
        usable = unlocked("shadow"),
        missable = true,

        now = lands("curse_of_recklessness", CURSES),
        handler = lands("curse_of_recklessness", CURSES),
    },

    curse_of_weakness = {
        id = 702,
        expects = "debuff", -- no damage (DB2, wowsims): its ticket takes its own avoid only
        copy = rest(CURSE_OF_WEAKNESS),
        cast = 0,
        cooldown = 0,
        gcd = "spell",

        spend = byRank(CURSE_OF_WEAKNESS_COST, CURSE_OF_WEAKNESS),
        spendType = "mana",

        startsCombat = true,
        known = knows(CURSE_OF_WEAKNESS),
        usable = unlocked("shadow"),
        missable = true,

        now = lands("curse_of_weakness", CURSES, true),
        handler = lands("curse_of_weakness", CURSES, true),
    },

    siphon_life = {
        id = 18265,
        debuffApplication = "siphon_life",
        copy = rest(SIPHON_LIFE),
        cast = 0,
        cooldown = 0,
        gcd = "spell",

        spend = byRank(SIPHON_LIFE_COST, SIPHON_LIFE),
        spendType = "mana",

        startsCombat = true,
        known = knows(SIPHON_LIFE),
        usable = unlocked("shadow"),
        missable = true,

        now = lands("siphon_life"),
        handler = lands("siphon_life"),
    },

    -- The channels: unhasted (wowsims: the rows carry no haste attribute); a channel's `handler` never runs in Hekili's
    -- simulation (`start`).
    drain_life = {
        id = 689,
        interruptAction = drainInterruptAction,
        defensives = true,
        copy = rest(DRAIN_LIFE),
        cast = 5,
        channeled = true,
        tick_time = 1,
        cooldown = 0,
        gcd = "spell",

        spend = byRank(DRAIN_LIFE_COST, DRAIN_LIFE),
        spendType = "mana",

        startsCombat = true,
        known = knows(DRAIN_LIFE),
        usable = unlocked("shadow"),
    },

    drain_soul = {
        id = 1120,
        interruptAction = drainInterruptAction,
        copy = rest(DRAIN_SOUL),
        cast = 15,
        channeled = true,
        tick_time = 3,
        cooldown = 0,
        gcd = "spell",

        spend = byRank(DRAIN_SOUL_COST, DRAIN_SOUL),
        spendType = "mana",

        startsCombat = true,
        known = knows(DRAIN_SOUL),
        usable = unlocked("shadow"),
    },

    wrack = {
        id = 1316697,
        cast = 6,
        channeled = true,
        tick_time = 1,
        cooldown = 0,
        gcd = "spell",

        spend = 200,
        spendType = "mana",

        startsCombat = true,
        known = knows({ 1316697 }),
        usable = unlocked("shadow"),

        now = lands("wrack"),
        start = lands("wrack"),
    },

    rain_of_fire = {
        id = 5740,
        copy = rest(RAIN_OF_FIRE),
        cast = 8,
        channeled = true,
        tick_time = 2,
        cooldown = 0,
        gcd = "spell",

        spend = cataclysmic(RAIN_OF_FIRE_COST, RAIN_OF_FIRE),
        spendType = "mana",

        startsCombat = true,
        known = knows(RAIN_OF_FIRE),
        usable = unlocked("fire"),
    },

    hellfire = {
        id = 1949,
        copy = rest(HELLFIRE),
        cast = 15,
        channeled = true,
        tick_time = 1,
        cooldown = 0,
        gcd = "spell",

        spend = cataclysmic(HELLFIRE_COST, HELLFIRE),
        spendType = "mana",

        startsCombat = true,
        known = knows(HELLFIRE),
        usable = unlocked("fire"),
    },

    -- 120 s category cooldown. The wowsims lines cast it for damage; its heal is `death_coil_defensive`'s (below).
    death_coil = {
        id = 6789,
        expects = "travel",
        velocity = 24,
        school = "shadow",
        copy = rest(DEATH_COIL),
        cast = 0,
        cooldown = 120,
        gcd = "spell",

        spend = byRank(DEATH_COIL_COST, DEATH_COIL),
        spendType = "mana",

        startsCombat = true,
        known = knows(DEATH_COIL),
        usable = unlocked("shadow"),

        handler = function()
            setCooldown("death_coil_defensive", 120)
        end,
    },

    -- Death Coil as a defensive (L1808): the same spell under its own key on the Defensives toggle (`variantOf`: the
    -- spell's IDs and the belief's record stay death_coil's), so the toggle routes this use alone.
    death_coil_defensive = {
        id = 6789,
        variantOf = "death_coil",
        copy = rest(DEATH_COIL), -- its ranks (a variant's copy maps no IDs: Spec/Abilities.lua)
        cast = 0,
        cooldown = 120,
        gcd = "spell",

        spend = byRank(DEATH_COIL_COST, DEATH_COIL),
        spendType = "mana",

        startsCombat = true,
        known = knows(DEATH_COIL),
        usable = unlocked("shadow"),
        toggle = "defensives",

        handler = function()
            setCooldown("death_coil", 120)
        end,
    },

    -- Our Immolate on the target is its condition (wowsims conflagrate.go); 10 s category cooldown.
    conflagrate = {
        id = 1293817,
        copy = rest(CONFLAGRATE),
        cast = 0,
        cooldown = 10,
        gcd = "spell",

        spend = cataclysmic(CONFLAGRATE_COST, CONFLAGRATE),
        spendType = "mana",

        startsCombat = true,
        known = knows(CONFLAGRATE),
        usable = function(sim, ability)
            if not debuff.immolate.up then
                return false, "no immolate"
            end
            return castUsable(sim, ability, locked_out_fire, "fire locked out")
        end,

        now = conflagrated(),
        handler = conflagrated(),
    },

    -- A Soul Shard; 15 s category cooldown.
    shadowburn = {
        id = 17877,
        copy = rest(SHADOWBURN),
        cast = 0,
        cooldown = 15,
        gcd = "spell",

        spend = cataclysmic(SHADOWBURN_COST, SHADOWBURN),
        spendType = "mana",

        startsCombat = true,
        known = knows(SHADOWBURN),
        usable = sharded(),

        now = burned(),
        handler = burned(true),
    },

    searing_pain = {
        id = 5676,
        copy = rest(SEARING_PAIN),
        cast = function()
            return 1.5 * haste
        end,
        cooldown = 0,
        gcd = "spell",

        spend = cataclysmic(SEARING_PAIN_COST, SEARING_PAIN),
        spendType = "mana",

        startsCombat = true,
        known = knows(SEARING_PAIN),
        usable = unlocked("fire"),
        missable = "demonic_brand",

        now = branded(false),
        handler = branded(true),
    },

    incinerate = {
        id = 412758,
        expects = "travel",
        velocity = 20,
        school = "fire",
        copy = rest(INCINERATE),
        cast = baned(2.5),
        cooldown = 0,
        gcd = "spell",

        spend = cataclysmic(INCINERATE_COST, INCINERATE),
        spendType = "mana",

        startsCombat = true,
        known = knows(INCINERATE),
        usable = unlocked("fire"),
    },

    -- 6 s, -0.4 s a rank of Bane (DB2 17788 effect 1), then Decimation's -20% a rank (440873 effect 0 at the talent's
    -- rank: wowsims's logs 2.4 s = (6 - 2) x 0.6 at 5/5 and 2/2); 60 s, -45% a rank of Decimation (440870 effect 1); a
    -- Soul Shard, none under Decimation.
    soul_fire = {
        id = 6353,
        -- the time-to-die hint's execute line (lane B8): Decimation's damage below 35% (wowsims pin e5a9cd2a2d
        -- sim/warlock/talents_demonology.go, IsExecutePhase35)
        ttdBelow = { pct = 35, talent = "decimation" },
        expects = "travel",
        velocity = 24,
        school = "fire",
        copy = rest(SOUL_FIRE),
        cast = function()
            local c = 6 - 0.4 * talent.bane.rank
            if buff.decimation.up then
                c = c * (1 - 0.2 * talent.decimation.rank)
            end
            return c * haste
        end,
        cooldown = function()
            return 60 * (1 - 0.45 * talent.decimation.rank)
        end,
        gcd = "spell",

        spend = cataclysmic(SOUL_FIRE_COST, SOUL_FIRE),
        spendType = "mana",

        startsCombat = true,
        known = knows(SOUL_FIRE),
        usable = sharded(true, "decimation"),

        handler = function()
            local proc = buff.decimation
            local castStart = buff.casting.applied
            local waived
            if castStart > 0 then
                waived = proc.applied > 0 and proc.applied <= castStart and proc.expires > castStart
            else
                waived = proc.up
            end
            if not waived then
                spendShard(warlock_forecast)
            end
        end,
    },

    life_tap = {
        id = 1454,
        copy = rest(LIFE_TAP),
        displayPlayerFloor = lifeTapPlayerFloor,
        cast = 0,
        cooldown = 0,
        gcd = "spell",

        startsCombat = false,
        known = knows(LIFE_TAP),
        usable = unlocked("shadow"),

        now = tapped(),
        handler = tapped(true),
    },

    auto_attack = {
        id = ATTACK[1],
        texture = 135274, -- INV_Sword_04: the same Attack artwork with every equipped weapon.
        cast = 0,
        cooldown = 0,
        gcd = "off",
        startsCombat = true,
        known = knows(ATTACK),
        usable = function()
            if
                state.warlock_hard_controlled
                or not state.warlock_contextual
                or not state.warlock_engaged
                or ranged.wand
                or state.main_hand.size == 0
                or buff.casting.up
                or warlock_forecast.attacking
                or plain(Facade.C_Spell.IsCurrentSpell(ATTACK[1])) ~= false
            then
                return false, "requires an equipped melee weapon and autoattack off"
            end
            local inRange = plain(Facade.C_Spell.IsSpellInRange(ATTACK[1], "target"))
            return inRange == true or (inRange == nil and target.within5 and not target.outside5),
                "requires confirmed melee range"
        end,
        handler = function()
            warlock_forecast.attacking = true
        end,
    },

    shoot = {
        id = SHOOT,
        texture = 132317, -- Ability_ShootWand
        expects = "travel",
        velocity = 20,
        school = "physical",
        cast = wandSpeed,
        channeled = true,
        tick_time = wandSpeed,
        cooldown = 0,
        gcd = "off",

        startsCombat = true,
        known = knows({ SHOOT }),
        usable = function()
            if not ranged.wand then
                return false, "requires equipped wand"
            end
            if
                state.moving
                or state.warlock_hard_controlled
                or buff.casting.up
                or warlock_forecast.shooting ~= false
            then
                return false, "cannot start wand shooting"
            end
            return plain(Facade.C_Spell.IsSpellUsable(SHOOT)) == true and plain(
                Facade.C_Spell.IsSpellInRange(SHOOT, "target")
            ) == true,
                "shoot unavailable or target range unknown"
        end,

        now = shot(),
        start = shot(true),
    },

    -- Off the GCD; 180 s.
    amplify_curse = {
        id = 18288,
        cast = 0,
        cooldown = 180,
        cooldownAfter = "amplify_curse", -- cooldown on event (attribute 0x02000000): it starts when the aura ends
        gcd = "off",

        startsCombat = false,
        toggle = "cooldowns",
        known = knows({ 18288 }),
        usable = unlocked("shadow"),

        now = function()
            applyBuff("amplify_curse")
        end,
        handler = function()
            applyBuff("amplify_curse")
        end,
    },

    summon_imp = summon("imp", 688, 0.8),
    summon_voidwalker = summon("voidwalker", 697, 1, true),
    summon_succubus = summon("succubus", 712, 1, true),
    summon_incubus = summon("incubus", 713, 1, true),
    summon_felhunter = summon("felhunter", 691, 1, true),

    -- The talent's (18788): no cast time, cost, cooldown or GCD row (DB2); needs a demon out.
    demonic_sacrifice = {
        id = 18788,
        cast = 0,
        cooldown = 0,
        gcd = "off",

        startsCombat = false,
        known = knows({ 18788 }),
        usable = function(sim, ability)
            local p = pet -- the simulation's; the belief's `now` context has none (the client's answer decides)
            if p and not demonOut(p) then
                return false, "no demon"
            end
            return castUsable(sim, ability, locked_out_shadow, "shadow locked out")
        end,

        now = sacrifices(),
        handler = sacrifices(),
    },
})

-- The kit's utility casts. Ranks, costs, and cooldowns come from the
-- pin's spell rows; `CostPct` ones as fractions of base mana.
do
    local FEAR = { 5782, 6213, 6215 }
    local FEAR_DURATION = { 10, 15, 20 }
    local HOWL_OF_TERROR = { 5484, 17928 }
    local HOWL_OF_TERROR_COST = { 150, 200 }
    local BANISH = { 710, 18647 }
    local BANISH_COST = { 100, 200 }
    local SUBJUGATE_DEMON = { 1098, 11725, 11726 }
    local SUBJUGATE_DEMON_COST = { 300, 500, 700 }
    local CREATE_HEALTHSTONE = { 6201, 6202, 5699, 11729, 11730 }
    local CREATE_HEALTHSTONE_COST = { 95, 240, 475, 750, 1120 }
    local HEALTH_FUNNEL = { 755, 3698, 3699, 3700, 11693, 11694, 11695 }
    -- The complete ten-second channel's health cost, with fractional ticks rounded up.
    -- Forever spell data: https://db.icy-veins.com/wow-forever/spells/11695 (rank 7).
    local HEALTH_FUNNEL_COST = { 71, 125, 194, 299, 395, 532, 699 }
    local DRAIN_MANA = { 5138, 6226, 11703, 11704 }
    local DRAIN_MANA_COST = { 95, 155, 225, 310 }
    local SHADOW_WARD = { 6229, 11739, 11740, 28610 }
    local SHADOW_WARD_COST = { 135, 195, 255, 320 }
    local DEMON_SKIN = { 687, 696 }
    local DEMON_SKIN_COST = { 50, 120 }
    local DEMON_ARMOR = { 706, 1086, 11733, 11734, 11735 }
    local DEMON_ARMOR_COST = { 275, 520, 800, 1150, 1580 }
    local DETECT_INVISIBILITY = { 132, 2970, 11743 }
    local DETECT_INVISIBILITY_COST = { 50, 90, 140 }
    local CURSE_OF_TONGUES = { 1714, 11719 }
    local CURSE_OF_TONGUES_COST = { 80, 110 }

    -- UNIT_COMBAT identifies the victim and school mask, but carries no attacker.
    -- Dark/Demonic Rune deal Shadow damage to the user. Also exclude the health
    -- paid by Life Tap and Health Funnel, regardless of the order of their events.
    local selfDamageWindow = { [16666] = 0.5, [27869] = 0.5 }
    for _, id in ipairs(LIFE_TAP) do
        selfDamageWindow[id] = 0.5
    end
    for _, id in ipairs(HEALTH_FUNNEL) do
        selfDamageWindow[id] = 10.5
    end
    local shadowDamageAt, selfDamageUntil
    local function excludeSelfDamage(event, _, _, spellID)
        local window = selfDamageWindow[spellID]
        if not window then
            return
        end
        local at = Facade.GetTime()
        if shadowDamageAt and at - shadowDamageAt <= 0.5 then
            shadowDamageAt = nil
        end
        if event == "UNIT_SPELLCAST_CHANNEL_STOP" then
            selfDamageUntil = at + 0.5
        else
            local duration = event == "UNIT_SPELLCAST_CHANNEL_START" and window or 0.5
            selfDamageUntil = math.max(selfDamageUntil or 0, at + duration)
        end
    end
    spec:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player", nil, excludeSelfDamage)
    spec:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_START", "player", nil, excludeSelfDamage)
    spec:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_STOP", "player", nil, excludeSelfDamage)

    spec:RegisterEvent("UNIT_COMBAT", function(_, unit, kind, _, amount, schoolMask)
        -- EventFacade replaces secret fields with nil. WOUND is the damage signal
        -- when the amount is hidden. Ignore zero damage when the amount is readable.
        if unit == "player" and kind == "WOUND" and schoolMask == 32 and (amount == nil or amount > 0) then
            local at = Facade.GetTime()
            if not selfDamageUntil or at > selfDamageUntil then
                shadowDamageAt = at
            end
        end
    end)
    local function clearShadowDamage()
        shadowDamageAt = nil
    end
    spec:RegisterEvent("PLAYER_REGEN_DISABLED", clearShadowDamage)
    spec:RegisterEvent("PLAYER_REGEN_ENABLED", clearShadowDamage)
    spec:RegisterEvent("PLAYER_ENTERING_WORLD", function()
        shadowDamageAt, selfDamageUntil = nil, nil
    end)
    spec:RegisterStateExpr("warlock_recent_shadow_damage", function()
        return shadowDamageAt ~= nil and query_time < shadowDamageAt + 5
    end)

    -- A rescue can be stopped after a tick. Between pulls, budget for the whole channel.
    local function funnelPlayerFloor()
        if state.combat > 0 then
            return 0
        end
        local maximum = Facade.PlayerHealthMaximum()
        local cost = HEALTH_FUNNEL_COST[knownRank(HEALTH_FUNNEL)]
        if not maximum or not cost then
            return 101
        end
        local spent = state.warlock_forecast.healthSpent
        return state.max(80 + 100 * spent / maximum, 60 + 100 * (spent + cost) / maximum)
    end

    spec:RegisterStateExpr("warlock_funnel_available", function()
        if state.moving or warlock_forecast.funneled or Facade.PetAlive() ~= true then
            return false
        end
        if buff.casting.up and state.channel_interrupt ~= "health_funnel" then
            return false
        end
        local rank = knownRank(HEALTH_FUNNEL)
        if rank == 0 or plain(Facade.C_Spell.IsSpellInRange(HEALTH_FUNNEL[rank], "pet")) ~= true then
            return false
        end
        if combat <= 0 then
            return canPrepare(state)
        end
        if not state.warlock_outdoors or not state.warlock_alive then
            return false
        end
        if state.warlock_pve_target then
            return targetEngaged("target", "targettarget")
        end
        -- With our pet or nothing selected, its opponent can still confirm an outdoor PvE fight.
        return (plain(Facade.UnitExists("target")) == false or plain(Facade.UnitIsUnit("target", "pet")) == true)
            and plain(Facade.UnitAffectingCombat("pet")) == true
            and hostileNPC("pettarget")
    end)

    -- Saved custom packs may still use the original, readable-health condition.
    spec:RegisterStateExpr("warlock_funnel_safe", function()
        if not state.warlock_funnel_available then
            return false
        end
        local petHealth = Facade.PetHealthFraction()
        if not petHealth or petHealth <= 0 or petHealth > (combat > 0 and 0.30 or 0.55) then
            return false
        end
        local playerFloor = funnelPlayerFloor()
        if playerFloor == 0 then
            return true
        end
        local playerHealth = Facade.PlayerHealthFraction()
        return playerHealth ~= nil and playerHealth >= playerFloor / 100
    end)

    -- A buff on ourselves; a demon armor ends the other armor (one at a time).
    local function armored(aura)
        return function()
            removeBuff(aura == "demon_armor" and "demon_skin" or "demon_armor")
            applyBuff(aura)
        end
    end
    local function buffed(aura)
        return function()
            applyBuff(aura)
        end
    end
    -- A debuff on the target (Banish, Subjugate Demon).
    local function debuffed(aura)
        return function()
            applyDebuff("target", aura)
        end
    end

    spec:RegisterAbilities({
        soul_link = {
            id = 19028,
            cast = 0,
            cooldown = 0,
            gcd = "spell",
            spend = 0.20,
            spendBase = true,
            spendType = "mana",
            startsCombat = false,
            toggle = "defensives",
            known = knows({ 19028 }),
            usable = function(sim, ability)
                if not sim or Facade.PetAlive() ~= true or not demonOut(sim.pet) then
                    return false, "requires an active demon"
                end
                local range = plain(Facade.C_Spell.IsSpellInRange(19028, "pet"))
                if range == nil then
                    local _, upper = Facade.RangeLib("pet")
                    range = type(upper) == "number" and upper <= 100
                end
                if not range then
                    return false, "demon must be in Soul Link range"
                end
                return castUsable(sim, ability, sim.locked_out_shadow, "shadow locked out")
            end,
            now = buffed("soul_link"),
            handler = buffed("soul_link"),
        },

        create_healthstone = {
            id = CREATE_HEALTHSTONE[1],
            copy = rest(CREATE_HEALTHSTONE),
            cast = 3,
            cooldown = 0,
            gcd = "spell",
            spend = byRank(CREATE_HEALTHSTONE_COST, CREATE_HEALTHSTONE),
            spendType = "mana",
            startsCombat = false,
            toggle = "defensives",
            known = knows(CREATE_HEALTHSTONE),
            usable = sharded(false),
            handler = function()
                spendShard(warlock_forecast)
                warlock_forecast.madeHealthstone = true
            end,
        },

        -- 15% of base mana, 1.5 s (the pin's rows; Forever's own aura ids are the client's).
        fear = {
            id = 5782,
            school = "shadow",
            copy = rest(FEAR),
            cast = function()
                return 1.5 * haste
            end,
            cooldown = 0,
            gcd = "spell",

            spend = 0.15,
            spendType = "mana",

            startsCombat = true,
            known = knows(FEAR),
            usable = unlocked("shadow"),

            -- Predict the selected target for custom lists. The live target aura comes from observation, since
            -- a cast can be resisted and PvP effects can end early.
            handler = function()
                applyDebuff("target", "fear", FEAR_DURATION[knownRank(FEAR)] or FEAR_DURATION[1])
            end,
        },

        -- 2 s cast, 40 s category cooldown. Only an observed target aura establishes who this caster-centered area hit.
        howl_of_terror = {
            id = 5484,
            school = "shadow",
            copy = rest(HOWL_OF_TERROR),
            cast = function()
                return 2 * haste
            end,
            cooldown = 40,
            gcd = "spell",

            spend = byRank(HOWL_OF_TERROR_COST, HOWL_OF_TERROR),
            spendType = "mana",

            startsCombat = true,
            known = knows(HOWL_OF_TERROR),
            usable = unlocked("shadow"),
        },

        banish = {
            id = 710,
            school = "shadow",
            copy = rest(BANISH),
            cast = function()
                return 1.5 * haste
            end,
            cooldown = 0,
            gcd = "spell",

            spend = byRank(BANISH_COST, BANISH),
            spendType = "mana",

            startsCombat = true,
            known = knows(BANISH),
            usable = unlocked("shadow"),

            now = debuffed("banish"),
            handler = debuffed("banish"),
        },

        -- 3 s cast, a Soul Shard (the pin's rows; its 300 s is the control's duration, no cooldown row).
        subjugate_demon = {
            id = 1098,
            school = "shadow",
            copy = rest(SUBJUGATE_DEMON),
            cast = function()
                return 3 * haste
            end,
            cooldown = 0,
            gcd = "spell",

            spend = byRank(SUBJUGATE_DEMON_COST, SUBJUGATE_DEMON),
            spendType = "mana",

            startsCombat = true,
            known = knows(SUBJUGATE_DEMON),
            usable = sharded(),

            now = debuffed("subjugate_demon"),
            handler = function()
                spendShard(warlock_forecast)
                applyDebuff("target", "subjugate_demon")
            end,
        },

        -- The pin's channels (10 s and 5 s, a tick a second, unhasted as Drain Life). Health Funnel needs a demon out.
        -- The recovery guard reserves a full Funnel between pulls. In combat the client decides if it can start.
        health_funnel = {
            id = 755,
            toggle = "defensives",
            displayPlayerFloor = funnelPlayerFloor,
            copy = rest(HEALTH_FUNNEL),
            cast = 10,
            channeled = true,
            tick_time = 1,
            cooldown = 0,
            gcd = "spell",

            startsCombat = false,
            known = knows(HEALTH_FUNNEL),
            usable = function(sim, ability)
                if Facade.PetAlive() ~= true then
                    return false, "requires a living pet"
                end
                if plain(Facade.C_Spell.IsSpellUsable(HEALTH_FUNNEL[1])) ~= true then
                    return false, "Health Funnel is unavailable"
                end
                return castUsable(sim, ability, locked_out_shadow, "shadow locked out")
            end,
            start = function()
                warlock_forecast.funneled = true
                local rank = knownRank(HEALTH_FUNNEL)
                warlock_forecast.healthSpent = warlock_forecast.healthSpent + (HEALTH_FUNNEL_COST[rank] or 0)
            end,
        },

        -- shortcut: the mana Drain Mana gains (a tick takes up to its rank's amount, capped by the target's mana, which
        -- is unseen) is unmodelled; the live mana read corrects it. Upgrade if a priority casts it.
        drain_mana = {
            id = 5138,
            copy = rest(DRAIN_MANA),
            cast = 5,
            channeled = true,
            tick_time = 1,
            cooldown = 0,
            gcd = "spell",

            spend = byRank(DRAIN_MANA_COST, DRAIN_MANA),
            spendType = "mana",

            startsCombat = true,
            known = knows(DRAIN_MANA),
            usable = unlocked("shadow"),
        },

        -- 30 s category cooldown; the absorb's size is unmodelled.
        shadow_ward = {
            id = 6229,
            school = "shadow",
            copy = rest(SHADOW_WARD),
            cast = 0,
            cooldown = 30,
            gcd = "spell",

            spend = byRank(SHADOW_WARD_COST, SHADOW_WARD),
            spendType = "mana",

            startsCombat = false,
            known = knows(SHADOW_WARD),
            toggle = "defensives",
            usable = unlocked("shadow"),

            now = buffed("shadow_ward"),
            handler = buffed("shadow_ward"),
        },

        -- 2 s cast, a 1 h cooldown, 100% of base mana (the pin's CostPct 100; no summon modifier's mask reaches it); an
        -- Infernal Stone is the reagent (not read here); the demon is not modelled.
        inferno = {
            id = 1122,
            school = "fire",
            cast = function()
                return 2 * haste
            end,
            cooldown = 3600,
            gcd = "spell",

            spend = 1,
            spendType = "mana",
            spendBase = true, -- the 1 (100%) a fraction too

            startsCombat = true,
            toggle = "cooldowns",
            known = knows({ 1122 }),
            usable = unlocked("fire"),
        },

        demon_skin = {
            id = 687,
            copy = rest(DEMON_SKIN),
            cast = 0,
            cooldown = 0,
            gcd = "spell",

            spend = byRank(DEMON_SKIN_COST, DEMON_SKIN),
            spendType = "mana",

            startsCombat = false,
            known = knows(DEMON_SKIN),
            usable = unlocked("shadow"),

            now = armored("demon_skin"),
            handler = armored("demon_skin"),
        },

        demon_armor = {
            id = 706,
            copy = rest(DEMON_ARMOR),
            cast = 0,
            cooldown = 0,
            gcd = "spell",

            spend = byRank(DEMON_ARMOR_COST, DEMON_ARMOR),
            spendType = "mana",

            startsCombat = false,
            known = knows(DEMON_ARMOR),
            usable = unlocked("shadow"),

            now = armored("demon_armor"),
            handler = armored("demon_armor"),
        },

        detect_invisibility = {
            id = 132,
            copy = rest(DETECT_INVISIBILITY),
            cast = 0,
            cooldown = 0,
            gcd = "spell",

            spend = byRank(DETECT_INVISIBILITY_COST, DETECT_INVISIBILITY),
            spendType = "mana",

            startsCombat = false,
            known = knows(DETECT_INVISIBILITY),
            usable = unlocked("shadow"),

            now = buffed("detect_invisibility"),
            handler = buffed("detect_invisibility"),
        },

        -- The curse slot's other two (one curse per target: CURSES); Tongues is a plain cast, Exhaustion the Affliction
        -- talent's (18223, 8% of base mana; wowsims leaves it a TODO). Amplify Curse reaches Exhaustion (DB2 18288).
        curse_of_tongues = {
            id = 1714,
            expects = "debuff", -- no damage
            copy = rest(CURSE_OF_TONGUES),
            cast = 0,
            cooldown = 0,
            gcd = "spell",

            spend = byRank(CURSE_OF_TONGUES_COST, CURSE_OF_TONGUES),
            spendType = "mana",

            startsCombat = true,
            known = knows(CURSE_OF_TONGUES),
            usable = unlocked("shadow"),
            missable = true,

            now = lands("curse_of_tongues", CURSES),
            handler = lands("curse_of_tongues", CURSES),
        },

        curse_of_exhaustion = {
            id = 18223,
            expects = "debuff", -- no damage
            cast = 0,
            cooldown = 0,
            gcd = "spell",

            spend = 0.08,
            spendType = "mana",

            startsCombat = true,
            known = knows({ 18223 }),
            usable = unlocked("shadow"),
            missable = true,

            now = lands("curse_of_exhaustion", CURSES, true),
            handler = lands("curse_of_exhaustion", CURSES, true),
        },

        -- The Demonology talent (18708): 300 s, off the GCD (no GCD row), the next summon 5.5 s faster for half the mana
        -- within 15 s (the summons above read the buff).
        fel_domination = {
            id = 18708,
            cast = 0,
            cooldown = 300,
            gcd = "off",

            startsCombat = false,
            toggle = "cooldowns",
            known = knows({ 18708 }),
            usable = unlocked("shadow"),

            now = buffed("fel_domination"),
            handler = buffed("fel_domination"),
        },
    })

    -- Cooldown Manager items whose spells are bag items' uses (Healthstone, Soulstone Resurrection; no pin row): a
    -- passive registration only names each ID for the Cooldown Manager map. No ability is made and nothing is tracked
    -- (Tracked.lua tracks a spellbook rank; an item's use is never in the spellbook): the cooldown is Hekili_Shared's
    -- healthstone's.
    for _, id in ipairs({ 6262, 6263, 5720, 5723, 11732, 20707, 20762, 20763, 20764, 20765 }) do
        spec:RegisterAbility("track_use_" .. id, { id = id, passive = true })
    end

    -- Not registered (one line each): Create Soulstone / Firestone / Spellstone (out of combat, a shard),
    -- Unending Breath (utility), Sense Demons (tracking), Eye of Kilrogg (a channel that moves the camera), Ritual of
    -- Summoning and Ritual of Doom (group rituals), Curse of Idiocy (the pin's row has no learn level: not trained).
end

-- Talents: { talent tree (1 Affliction, 2 Demonology, 3 Destruction: the dominant tree picks the spec), rank 1's spell,
-- max rank }: Forever's live tree, wowsims/forever's (ui/sim/talents/trees/warlock.json: 17, 19 and 16 nodes, each
-- spell in the DB2), keys its field names in snake_case.
spec:RegisterTalents({
    -- Affliction (tree 1)
    improved_life_tap = { 1, 18182, 2 },
    suppression = { 1, 18174, 5 },
    improved_corruption = { 1, 17810, 5 },
    grim_reach = { 1, 18218, 2 },
    soul_harvest = { 1, 437032, 2 },
    improved_drains = { 1, 403511, 3 },
    improved_bane_of_agony = { 1, 18827, 2 },
    fel_concentration = { 1, 17783, 3 },
    amplify_curse = { 1, 18288, 1 },
    pandemic = { 1, 427712, 3 },
    malevolence = { 1, 1310949, 5 },
    nightfall = { 1, 18094, 2 },
    curse_of_exhaustion = { 1, 18223, 1 },
    siphon_life = { 1, 18265, 1 },
    soul_siphon = { 1, 17804, 3 },
    shadow_mastery = { 1, 18271, 5 },
    wrack = { 1, 1316697, 1 },
    -- Demonology (tree 2)
    improved_health_funnel = { 2, 18703, 2 },
    improved_imp = { 2, 18694, 3 },
    demonic_embrace = { 2, 18697, 5 },
    unholy_power = { 2, 18769, 5 },
    demonic_aegis = { 2, 1235316, 2 },
    improved_voidwalker = { 2, 18705, 3 },
    fel_vitality = { 2, 18731, 3 },
    demonic_energies = { 2, 1225214, 2 },
    improved_sayaad = { 2, 18754, 3 },
    demonic_sacrifice = { 2, 18788, 1 },
    master_summoner = { 2, 18709, 2 },
    decimation = { 2, 440870, 2 },
    fel_domination = { 2, 18708, 1 },
    demonic_brand = { 2, 1293695, 3 },
    improved_felhunter = { 2, 1225217, 3 },
    soul_link = { 2, 19028, 1 },
    demonic_knowledge = { 2, 412732, 3 },
    master_demonologist = { 2, 23785, 5 },
    demonic_pact = { 2, 425464, 1 },
    -- Destruction (tree 3)
    destructive_reach = { 3, 17917, 2 },
    improved_shadow_bolt = { 3, 17793, 5 },
    bane = { 3, 17788, 5 },
    molten_skin = { 3, 1225220, 5 },
    cataclysm = { 3, 17778, 3 },
    aftermath = { 3, 18119, 5 },
    ruin = { 3, 17959, 5 },
    shadowburn = { 3, 17877, 1 },
    intensity = { 3, 18135, 3 },
    agonizing_flames = { 3, 17927, 3 },
    conflagrate = { 3, 1293817, 1 },
    pyroclasm = { 3, 18073, 2 },
    bane_of_havoc = { 3, 1225228, 1 },
    fire_and_brimstone = { 3, 412751, 3 },
    shadow_and_flame = { 3, 426316, 5 },
    incinerate = { 3, 412758, 1 },
})

-- Packs from the talents (Engine/Schema/Selectors.lua; after the Hekili classic branch's pack selectors).
-- SM Ruin (31/0/20) stops Affliction at Shadow Mastery and takes Ruin from Destruction; the Affliction build
-- (35/11/5, aff_wrack) goes on to Wrack (an older Affliction build took Ruin too, so Ruin alone does not tell them
-- apart). Shadow Brand and Demonology are both 2/31/18: only Shadow Brand takes Improved Shadow Bolt (the fire brand
-- build spends those points on Aftermath). Any other build runs its tree's default.
spec:RegisterSelector("sm_ruin", { spec = "affliction", pack = "SM Ruin (wowsims.com)" }, function(tab1, tab2, tab3)
    return tab1 > tab2 and tab1 > tab3 and talent.ruin.rank > 0 and talent.wrack.rank == 0
end)
spec:RegisterSelector(
    "shadow_brand",
    { spec = "demonology", pack = "Shadow Brand (wowsims.com)" },
    function(tab1, tab2, tab3)
        return tab2 > tab1 and tab2 > tab3 and talent.improved_shadow_bolt.rank > 0
    end
)

-- The assigned curse (tools/wowsims/apl.lua rule 16; the recipes' `select`): wowsims's Curses class option, a choice
-- the packs' curse lines read as `settings.assigned_curse='<key>'`; every build's (and so the harness's) is Elements.
spec:RegisterSetting("assigned_curse", "elements", {
    type = "select",
    name = L["Assigned Curse"],
    desc = L["The curse the wowsims.com priority keeps on the target (wowsims's Curses option). No Curse: none."],
    values = { -- a curse's entry is its token: the kit draws the client's own icon and name
        elements = "{spell:440892}",
        recklessness = "{spell:704}",
        weakness = "{spell:702}",
        nocurse = L["No Curse"],
    },
    width = "full",
})

-- (L1808, owner "Setting per line") the health threshold of the packs' Death Coil defensive key (35%) lines (the recipes'
-- `extra`, the def-int-beyond-wowsims review's defaults): a 1-100 slider on every spec
spec:RegisterSetting("death_coil_defensive_health", 35, spec:HealthOption("death_coil_defensive"))
-- (X4) Shatter Curse's threshold: every pack's low-health line (translator rule 13, Protection Warrior's 50%), every
-- spec, shown to an Orc alone (L1839 (b), the race its `known` reads)
local shatter = spec:HealthOption("shatter_curse")
shatter.hidden = function()
    return state.race.orc ~= true
end
spec:RegisterSetting("shatter_curse_health", 50, shatter)

-- BEGIN generated settings: `make wowsims-settings` writes these lines from tools/wowsims/settings/warlock.lua
-- (edit that file, not these lines; tests/Forever/settings_generated_spec.lua)
local SETTINGS_SECTIONS = {
    rotation = { name = L["Rotation"], desc = L["When the priority recommends its spells."] },
}
spec:RegisterSetting("doom_tick", 60, {
    type = "range",
    name = L["{spell:603} Minimum Time to Die"],
    desc = L["{spell:603} is cast only on a target with at least this long left to live."],
    min = 1,
    max = 120,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.rotation,
    spell = "bane_of_doom",
    advanced = true,
    unit = "seconds",
}, "affliction")
-- END generated settings

-- The priorities, written by `make packs` (tools/make_pack.lua) from APLs/packs.lua and APLs/*.simc; edit those and
-- run it, never this block (tests/Forever/warlock_spec.lua checks it matches). Each pack's .simc is generated from its
-- wowsims recipe (`make wowsims-packs`, tools/wowsims/specs/warlock_*.lua).
spec:RegisterPack(
    "Affliction (wowsims.com)",
    20261204001,
    [[Hekili:S3ZAVTUnw(BXFX1UUxh7CJZ2wehGU7(Lz3oDgmPa9BwrwsowtKLm0JKBwyKF77HusuuIp1lBNC9amZKRL45fp88G8iEwnF1FU6bBZyNv)X1ZU(25xp7MzZMV6H4327S6H9MwpB(e8h(M7G)3FBZgpxRy3a)3FC0RbVg5UlAQvWUXO38nVatBe0wN46f)38xTMlGJ27yT6H)63(x)()4)6)9xnjqC1dBDTTDshMtKLeS9RV)y8wN3Fm73UAtqOZloHV)OTZgZeV43F83(N)(7pc)m8x0ajX9ke6JU6vZqVaRNVYEF0viY1o6kGsmEne43P4Fy6)okWF8pbyk00pYd4dB4Vdqy2n69hnTTd8)b4pE25TOPV)4)TzS5VYHIg93)B)jaKTXX7J(1RU6j34TjRrmXvvE1Xambc38M1R)6n)812B28lay)D4rEU(pbGiij2oaXr7t88IGFW0hOi7e)NCc8bcjjcKiEoMH(ikfyZ03AVdavlZqN8rS1X0lE7xmbramGDM(MV)yOJvaqdVby8FeA76Bg(wgEaPO5liScVv0otpV3F0pz3AeRfSby7G)eHKx3665GiMqZ1O)i2m8jNyyWpHWEusuSPlMSSDwNSztgLGPrapHUbHUXUoi54)Y0f9AM7aTo0mONhiMYMU376JbYFf8xpasoYirK9)0Z8nerbs21i5iinIOeh7dDIIsqmmgZwb(XHbaUrAfyyh545yHNJd2VpW3XpEkOthgSbySvpyIvGIMUhjOqiyzQu0ytcqsE)KTB0EGamaHTXAhGKx(1z)K7MLPV89ZgMPVL9(gMVy66Hfv)pmGEYYRE11ZZioWaO4xCFXbbPCay6b)abCrXjyrIyOeSXa4pdqjlY8zhFXGk)nmYLnCHjSU0CVJHzySBuSyGTd0M2bYWCGnCq(t2AgAN)REo2drQdtlb1P2bV6Zh7rBnJJDcnSscJ4ivKJe0CeOVHK6PayAY(0NucSsqF6CEumOE8tG(fiB3y8KL9Y5isj9HtF2hg(WS)XER47wg5ehdRGJMsnCJ0)EiJ(HCgPUKvUAjTk5GseANraahASpa9SMkAkGqNlDesCLfq30xcOqZ9U2gHop547eAQKoUDgTUTLPVrM95u1vwOjrNfgTV7AGO))CQa08FgO(W9roPWM63XaDiY)W0TU3nB6Tl(r8)yN53uJQkm0IMGB(yX2XeS7Af46zaE7D8JYmqQwjJ3ifQQv8gP(Yggh80tEaHL)7rfgHrMvmCHzjtWxCnO6gO9D8jR05UUJqgocCoaZhhYF8(x2BK7EESq7(GcHbmcBUetzNpWarUEYguAOeed95WrMxMGepdWMXZSEygLJ6d0RoHbVhcMACgsYhUmL4qiEi4L207sBceWym3yygshoiDU4Sr5qMdoXXATGIkww3yTqtcazUVQj3Sjvc0YFpJiZno1XSyuYUDGpTnoEBt8HWmQIO0NpKE5GRpeWSVvMwlmsiqpZDqy5Y0AtrZlbU2VA69Ss8KLor0WOaVGceH8P80BQXJ7ogjwgcWGADsOpsrlDfNAWfLyzLSojsamJn9qrKB7a)dxldiR04Po(OjvBU4lzVCI3)yGmRqybuUhM0WZuOJ574yhrpGHdsb8uwyn15BowjXsw9I4uZWDbmAc5OnnS4I3tQxx8S0ZU(IawoLsdVuNyuObbG04kgj89pWLSe4zWcYi1i9bWkuiLe0(uSK8ggBCD8SzJiLWaqGBoFloX0RK7OuRwcngzVZmcwihzyTf9ILbVupyRd8kL1urMXSJkL2xkyKfuor7XX)jWtNDjxDOnVWcNPJk)dP7JGHDayvnXMp7Nsse)xipDAstexezECgoyDqu0WbPs6PUrg4)nHiZcRgmyE31ubBN6iaS5xOUrOKIfevatMpiAQ01pXXOyOAYQ5EEsbyMZNRx8HreiJnHaXdt2JEQMStvfhqtlAlZVwa2mAi6(5dt3eOPfpl1KaXwxXVxWpJYKAhyFjly14YzJ1pKcEmT1BwE5HRejYirxkequfeGeSEJIxUt9qpFKER9ccSHOScFJ1altiHHMwUMEgiSz8QRpqYdhrBYnpdGdJ0qSpAqH6DqySbANklIi3ZX8fiyCY7KTCfwYmole9ckxKlpct6a00ZMF0yWuQovXGaB8VzaPdZnGLIffODblFFdD8W7JxKMRh4q2dj5FBgf5(e4RlDF2w(d5W(hiQ08WCzMG1nvduCj4bEYZEW0Ip8F7doKg(SCj9t7tU8vhZN7lomh2SCx(t6bod7VdqXg3qhnzkMLRMboehXIjozurAewOCbAknuSUTWubLB)7xE9HSCrYIMZ0hSA5br4ofKrpVCrtSAxBh980hy9bf6SdMvIUBjFpmNa3tM72d5S)w2HfOrkaAX5K8wwB6J1ZnFkW)TSmxYelLFeo7f2XbjFVJ)WWprWO2A(sGf)HL(O0XXOQHYulxGGjl5mc3hbPGA)wMdMscxLorlbNp9c)o1wxK7(TbzBvyZfCzulfW6bZYU72fGoN82tN5qIXQc5bLSPq(v20F4Wyvn2ucMnZutn5CEA2EOd6)U5ZoWXqjwJJB8EmcSsPcWrU0dmVKKO2z(nJY)21AkI4PCmO6KAA2weBDXHqs9i6esRYX3zNRdGVclG4OM5N21Y(kNunLB6jtKjsyvj6yoPbkgRDaFdHpdG9Jw6tfuUsxBF8ZpmBkNAFgtn401o05z1RYrb6LvTtPWLVfVVdJbG3ruro(goIvgDpnopoYMsYrKxCyxFDg5WUkfAj6CX2eeMULQdhaSWlOLctNpnN2lamONhhGQBbGC24655esavPZyt9MYwnOO2jtipaFGXKJivdrf9EYYr8XODNkLWcsVG7ZJTPGNaZVq0nJelWoGh7Ele8VBXIddgLbJ06xmnEHMyYMOPv(yENpBwnxKNsNW)xCuHOVqpAXmzhAkvk2bb6EQh8W8Or8m6WvAvvKYX2zHL52POjYGlXfnfDrGYROC)r1aeEaJhFOQfM0GH4acPbHGFVwiHhmIMaXHsCrMxAXNgzGKoWMhOv9pIWltL90ujnv1Mj0wz3t6UILehyyghJw23G9etRnCooW)PeNs73mDeUceiKexaXgkY7K9SNlqkGvguozaoFBRzse61QlXq)Up7ItsQk1ua8kL0ad9wkCrUCJuJ0cwFRdBWTwauJRQ7QToOIDjp167In1Ew9ZjwhSlkRxouLgj7klz5gSBD1Gby2IooCqJYmRg0aB6t6LjME5gPw7RrA6vpmhnThYyQLlU4cmmikvFoBcSs0V4b4U2u1QlzNrv5SJ(ewDoCyWpp1KdhBGP6t6UNPvvrQrXOCI2Zqn2c5JMiartFKQhhIb)pFvHZNN9wLaBU1EdBGZ0vCt908RvvBCKQ8gg(JUIx6t(l84v3nm8iPAB6r(7iu1n581POwBKNlsDWmD0Qfc4oTcBATB7pg1xdz)dUuvnNMQQHFcETxv7JHOVdSKrNBE7fB9qf1KtOKQjPZOYZ76PPL8npD6pkvtJgjaXRgAQNa6txT00AxUYeiSQdDmFOTsXNW6N5ZtMDztVsQAMUWHnpBBxQzgXlz(EVszkVbPxQpM2vFmmAvNIQIr4bvut8D5W8dkD4t5Y1lvat)iPRvztuVkGrXPfEzc84pb2K6EPJSSXzpQ6QACHDd6pUv2cd()iwplkwTQdXZ9KY1D)I1bbSlBPwJYT2v4KdAnX5POIv4TxynJSRxDQWpxOMH5Jv1P0b6TAvtkcndQDLO05xgPtAXvq6Ko7IhDYj46gDYP4sgDY50vlQuIP)UqrNC(DnIQIKAW13O(y(4ELHoPVVOqN0JxpOt(aDPGkIwBGU0XIy6674rnVaqNCeU2pN0xx2NtoFVIppnt6SUx6URZZj9ZL45K(8Q7CsVEHDoPlUMoNCeUCoN0)xjNtobxeNt6GRFZjNvx6MteDvBIZErNDzr2fSjVOUv76U0qY9zx2eU8G1LhsUSJFLyKl)(7K9qpafAtqp1ng35qOGlcyUXo7I0aSmAdGYFycVCeyPiMFXGgc0qEN5)oi0azauyS3sPm(AgrG4aYcAxIxSBEI5PtvEbp5APeQ0NSi6LhLcJPXU7CqzMA76Cp3dHmjnc38YtiR8fUF(ywrI2Crg9J2buc1xg(lN3eWxs6ib63Ra6SFfk4JyEe3Do7WOm7PG3HqijbBd6TVTKDvuRPXlnHbir2rdY39N03)Lepu(eRD9qnHfaWYECEThLVn6v3Y4jC(DGKb8BGMYhpESIjqwzW8V7Kb81YScc8qM3WUxhvvV9qo1WEk)dhjReagXzj5xwm(kzRkhF3C51vWaEJozpW5YOtrdsU0QiqySGzahPFgN2W5R7zfqCiPIWRlF06Iihrr(oI(WO(6SHBCFABSrMo393otgQl8sKdrASKDiPOyGr7USbczJ24bHJo62VC7pAT1ehBEgQUkJWlovVjZMoB(47xEn1HkuPI8it8upandEOL4HxjVuvhl9za2AMMztjXcKv8LWKIQ8fS0pjRqHfmeG0RZ6AEScP4qNVGVHgLUSfSv5sE38dRPOAikVJ5SkQ8oIMk7Va53RvL(lAvL(KwnZUKxsR6SWCOedvzfnZD8SxfeftD8gkcpBj)pkjjFEEA81gnAWOrA8AmhSi9hLeSGJOyZ)t6jvdVl(4G4IlYNyJc8OXhPd2TM2tjte9Lu1KjLYsb0etv(SKuxbVwN5onjPpOtmKp)RMmPuqzhZjKJ5IjnyDDNu4N60sfFGssdOvKhEPHfmsIB2bfoYl7Pf5kxM)z24gVtAu1J5qJ6fXt5OgUBHsj8ejL0CZKUIiUgrB69TKpIB0MCe73ZPmnY3GHSscJkl9LFD8HmyeKeh5A7SGJDK2RZQ3ulhUz(1QjhPtWcNRAoY4)zCO)m0VOfwe85FvKopvbTivtOuLVKRkOytbgkou)bPIZIFUK9gQcY7q5FllrdGFP1Wiz6Vu0NyHIm6fBss6aLLpXpx)pKaL57lExcQMh09qEqJeN1j3KoBWhmbEuKTjGsfPu(wLvYgtMszgaIpyMm48TKw(lgnptWgs(ded0dfEYk)0SSsLIrPaEKaaNV06lcrmw7A8DlhXLJYh)K5tXPZoMv5MIghosmjwEFuUtebN98jsPgmDuEFzi7oh57lQW)sJfQLqXxAjjFNikKh3m66Fu4RF(WrYOsUC1x)qWvsOY8)dN9VqZZUQW5Ye5x7mhFxmZxCXhZfFmIxMDXhdNnu(m2pdhQuLVgEd58HZurPQ85CMZDkO0o23Jh9zE1uFnYCNC91n2XWO8DGF(ppl7B7KCGCJzprU6EKCRE4fNWiGUw9hxp76BNF9SBMnB(QhqN1B0Q)C1de5e8p(J5OFj7SSx9FU6bkp1Oh(qklcVcowbyWHUXoHUWFjvS2CF4TjprjoXB6KfJxCPUXBIF8U0rEl8K3cx5n0xERCMl341r0D(zJ)8okPrvc2U1TGS0g7W8gpUmLQmh7WuhpYmwFK84QyWrLMEHkIC4u7jsv6KxCfDXv0fxrTp3svc3U1aNQSl740lpUmNkAvPRPZEgSVYXe5I6RvCrL7sYllXRUXHKQuoBQVJEnNtq8eV6HknobEjxMlZOQ5mAXwogKC5EK6QPsHAlQk)i1mlZLtcVyoYjUI7L)AsBN(ofWqAQSslsGNomVoJaiyw8PqyGy4BemhxeuunzRQQu1O7bWgpMnEvlBaCCUQiR9DfjI7xuH7pwCAwGQh5(Kq9fr8vhORiiKjmqqEBRspP53yLn)kRSo3zLvAYcig()qtgMDxbp3zwvTEbe3)ZISAGIgb5zLUajR5Yko0FRlrZsmJ2xnMio9xuXP0LNzFYP1OirBo3oFMk2nVqs7twvJYyTfSOOqUOBsd1K7AyZAatoIcYQ4t7OTetXsCHFvhQ(SoKjpff2FJJGGNUcRFV8y(BxVCO(UerSC1GMez8VusADGuObBSdAHsd2hobdJ(6)s2TqCBBYdnPlpGNzQgqhjUdAa990mrZSrwnCoIrPIDQSdeIC2x0wyxVAez50CE)eO7i4JtNGOM9dbSmquCznugWtXN0viowTfIMiheg1MS0yEGPlrG2cK6jX4P1mO6S9ztBIqS3p82)imyWM6zxMWHvvPR5jjkmxRBrEuCFM8rkLUkTscmhR7bk(Xob2mLbMVXxSiquKRTjybEMmZ1mZFwR72eF4dW4ArB7iVZkihmT7M)wJwSaL4)00dkWIgrHWwCx419chYd(a0wkQEBXxVgtbwexn82sxBFODbzMEAKAyhq)UvbMYefel(EnUdiH6CR8ZiO5yY9W51fZFnUz(XIBrXlJFXoqC3U2IWN7ja9Anc1P5wGNsff6FZpr1ltS95eB1Bdk5tVFvuojDKbsmo0nzaQwKr9WmglI243ItWiTvqWd06CV5NNfLE9ldmjjCRCZhrr3TOPuf972rTqJdY4lSD(VkkCtfgf0HH4wVfyKkkqo57SVo4K1CbLPbQoTbMmeTxEYZIxhYquE6CipDspxw(9yoryWrY3vYAWk60qoWKIOahuM6ynig2S70ltrnZCdZhn0BPoCHK(2bc13uBl5QALhRWfzf4)ZmbOAofxfZTKn2FcbXLUsTLUHhvVfTXbEikuYY9aeEmg3EbcE6rgmdk3Bqud4Q9ie8SGamuQ7EOg0TU3HGOfj2llUHHftlYrzD6PiiIr3cAH6oSMM0uFXl3(UncImRAsSsMSi17cIQv9vd9ebXS1gISH5sAli1x4522EucIyRA)RI87MJL8JsqeZPmmQqw3oJB8MA2WsetjSdatnIQycQMjIa6rREqc)l5rmMRAuTQCyrNtmy0kYUlVE(q9uCpoDkfmtu10ohvBD5R(QjQGPZQM9LmhRIo7okJDt7l1GvWeUWdjpn2jyG2sjUM25vWixySW59sfXoklAjlA3twWOSQHDztuC3R6oC6HabzTRfmvRWc)Pr9chWOiJ8uHNUyH2HNkPjVGXMiJ4s3F7M19xW4tyDTvPDWicV1UTWGXQil3m9jgnrR6(fdgTc3FbsdKrb(stsJTrYGHUWaJl3zzuGI63(xWixOvUsTCM(b3ImYX2)y0v7Tz9KgmXikLFQ(9IkQintKk9hgmWfLhErZNrfSjF9hTUl2iOn2GtivyjHuPLjWgJjhQNS)Oh40xBsVoomqTEHvpK(9sfZzVzvMKO6yYI6(wGdMu1Tcl4xtjehh15lWRQ5prOK0(CKIrmi1TwxP7loY5dMFPup1bJ0Qw8eHuMMUJA(PQ9mzVVe1BkLtfxS1ySkYsgDLyqtl9rF6btivTIvGYYqGxN4PEYJmjb56JfJ(Q25eHEETQhnrp)l1ye2z2Yrk5n3TX)q)1GBo(D4gMeus3Cx814lA7lrcOQwxViGici8N52nvTPtjGQU(r6xISQV)z2L)TUNajRPav3UCsc3UcKMlqlUDTqsu171sjP8aoZS5sTgQm0p9ximZvNYCRBB8qy0x1nkDVhc9n43SoUJO6((GWUput7TpsRbYM1)HK0aIAkvwGUQxl5DuliQURojFwcI6brfkIcl0PsrnCJIT6s0XewgiIRTnENhU(DmiENcUEnZivF2ByYwuEF8wdRprR52OCJOedLTTn6yFyOmlPQAasRkFDwS6YzTE5SwVCwRhRZk8YzTQeB6kiIVCwRxoRvmn3QJY5YzT2gk7YzTE5Sw7r1lCaJxoR1lN16LZA9YzTgF5SwvDwRvVLkJRXxedmJAVZmcqEKH1weSXdx(DCKwBFuS6ZztY1PPO7LmMRacYPHqroAC5J1v9K5JAFKT)B(VRKSxnCPRwpLCY6iZDxlz(4mTO8t9I6IERDtjNK(X8rEHKgmVYPKyXNCEn6cncVYXuCRWx3gGlVL2uiRMD42c6VYhqf9PtxvLLd6kDWt8BZTuQ6uFaCLofC145u1NBRrJUvsNULYbm9xohLmiwyzu0pQI6CaDYpwVM3aXpMDq860cXvScRzYq97s4nAjjVLw65(q)LWSVhvFsOAlab1lXzBM4PA4cVe2Lf(mj7MU((wNFqX0fFYLRJ9V)Uo2Rfluv7Qgxi5CwuHTCMhfvhFLRP0hSOTHP(gw6x5wM5MZ(lY9y9pL1lxr7N9mBtUI2R1kcoeyRtlRe1Q)TfNQ9WH2QH4QlUR55AKHyNX3L3OeA(M5mS7pgxJeA7mgUylikXSxUa3TQDLSjXVaZjWxlILNYdRVTt1L1UY4m6KRY9))25mkfggeii6zP)1tsPNIqHsHgAHaX8Dp7bTflj7Uk6Art6CdmJJlZAwF5OrBg(EsCJxRek3)FKCf1od0RozgkulOC3XLYA)sxifDimk1QVnH5Uxq(sU9fQHQ0DCNnAESUhtrkjY3ZSpsox2H1UJTk83tsjcjeuZtPx)rTqsPbag43Pnj)XQW(iTiZXKwNo49E6Htaq49Mfae(baeEaeEPs2)mSv7KBae(6TbKg3Wbq43PBSMvpFFaeE)p(aaH3LMhaHxsezcAzaq4v8PaGWxUdg1bi8tUYY3TpyKZ3E0)S)1LJNgSWiA89CG1n)d]]
)
spec:RegisterPack(
    "Demonology (wowsims.com)",
    20261204001,
    [[Hekili:S3vwZnoYr6Fl6foKlhtrPwS3Xt0ur4D3x8UZA7WAIyEJqGaGIWceGboKATHc9BFZQaqHcOY6ahKIsnFWEuJJ8QYkRmZQWhxD1QFF1DU2PER(Bxp)6VE11ZVz(8RwDx6l79wD3EBNhTFa(Jq7DW)))L3UOWOGOhE5T7h)C0Zj(7sM5eTBc5jFjiY2LqT1z(bP)1WvRrjCYEpNv39h)L)5V93)p)F(vxgfxD3wFxxV8xZlXrb3(13UpDR3B3xCTl3ef79Kx8B376TXoli9T7)l)JF7T7Hl)291isM)Le2NC5Z2XbropEP7(KljIRBYLejXAJFSN16y7q3z0lp7FLefo5Nb(bxlja0gx4VJi83p5T7TDDJc)j4pE07LKzaZStT)ve5A8)7F93bISnnDFYVE5Lp4NUnBnrvUSXJobOji(23SE9xU5xU2DZM)mq2FdUvGF4dajIYsDJi61(SGGe4cGOc6Dw4dErHGGKLa2Lap74qIKckB(tT3dOQJDSx5BS1ZoiD7FYgmeWlSZo0(T7J9CIaz4fGJ)9yx)q74xk4dylTFIWv4Ps2zhe829Hz7wtuTOnGAh97eM88w)apIWeBVM8hP2Xp4LcV8deUNKLKA7tflxV1zB2uijuze4tSFuSFQVhXo(pT9jpM9oW3JmogeaMPIb99(HuI8hr)XDGLJ9MeX(Fey)crOal7AIDeSgjCMJ9XEjjzefMYzNOW04iG3rHf0oXlWZHoghTFFuOxy6mWZooAdOyRUZ2j1hmYZ2tmuegSm3kATjdePGF21pzpiawGX2AThiYl)Y8F2FZY8h(25Jk86kEEl7NS9dOMQ)BbspD5Lp7heyLgzbs8t(p5rOujbSdGlWixsAg1KiNkrBSa9ZcCYsSF0luoPkFcRsBdknHzN279SSJt9tsLtSDG30oWgwsSrxuENT2XULxnWZDeXDywnQoZn65qCUNS1on1l2YjlobXQOMjKXiWFJy1ZjWSS953PgzvW(8X8KuW94Nb)lW2UX6bh3LxreL8Bo7Xq41hv8p27K(TLjEPPWm4KzCVUv(FpsW)qTI0wXQ0TK3L8IAc6GjaGgATpICVUAAQOWGBDKkC1nq3COmqX279DTI9EWl0l2wRC8158(2o2HwfXNZDxfPMcFw4Td9xdc9)NxdIwEzq6J3N4LtBURtj6iY6dZ26)T5Z(6I)n6)yN931ZQgk0IUWBCU46zdXDDI8dSG189ctkcqQ3jd7nL6Qv9e5RLnkn6HhcabR86jvbHjHvS8HrjByT4wi1DW774lw5JDdNGmAmS4amE8A5T3)0ERYLNNinUp4qybVHlQWuFXh4fjl9u8s5PsWc0xshvRYeLfybXmEuCfMXLS(v(zNWlVhsMAsbtkFDvoXXq(qWdT5GBTzuGYXYGHfmD0f5JfNmohQwGtEUwl4KILTnxlYGaiM7BgYTyqLrTYNZkXEJxBclMKTdQdXAJxW2SqinJMmk)(J4No4hcjmh6u41cVjKON9oiTCvET5S5PiF3NTdEulFkkNizucuIufJiRP8Wl65J)oblwbdOKADwCiXrlFgNEYLK54KTolrcntTdizKtlz03XcQnnDMxizq1fLFz7vl8HhdM5edtGkxHjp9mn(yHEEUj8VWOlYj8mrAnZ77EozPkM9s0u74DrcEcLSnpT4QNt5QU0rPh9dLrSsjLNE5lIXXgcbYZRyS0N)vuXsYkdoqfPw53aMHcLKq6wXs2tav17f4kMrktbGe38(EAMDqTLJYJAjnyK7o7eyICILZwYdwN8kwtH0Ibc3l0C21ML6VZZkb8k9Uv8EX2pbZljpsvqtwb1OmZhCJjnSGMprEf3ZkVgPOhtitULBzXkMRJcsXTBmI5f(aSoRBTfAjToXPol1fUpNVSLij2bdzmBvOIf1gDX6OKKrxKpyoZpXI(VzssrM7qm5VDnx(85R1alRu5rZKKQ5CnitXYC8sPFyMNv1RAOQwU4woblwF76fFymbQuZ1brrUWQYXVioHuifIyBhF7aictsQ1Z(HG30OX8trlZy81XgyxgFrLSgfNAr6SvvgCbEWmSjv6FHTh0)jfP0vj5YcrYuspqME0(JMcMl15rMz0MEnlO8j0f4yAmTRjL9zYlG23NedDyre7rS61Sts8FaIoL3xML)ujT)PrfX0q5CDLW84nmIb35XaW2hc)VdHAWtFrvH)U9wvE2Z(XdLAusBrvO8oDv8PXAa6uUCPbsUWSl7ipff3WyvINDmT5q2nsSroRyZrHzqqshLf4upNX89rOmPXcdu9Bg7TdyAY3UE2cwywEXHlq74cn5vShJeaz58jDWoxlNed08cLWXFxEtNGL1VqiDffsn7z6HitZRGK)THYSGJrvSVQWTCRdE7YRFTySSihgySYAtaKv5mq6EC5IUi2orXXz7j31qXgBMy50mgTyUqLjuYDlIjUQ4HQRlF4PXl3TXh7D7H6KFPOb9gK2TrAoRwH12H0im2pef(sr1cfML63IwXG47bf8Ud)1O3rYBT1(Pih8xl)w5VNGRgP6OsdcvSuRiO3ck7Z9LIfPRzC1Misn68P343Exv(IK6OPPzPvnNpYUrTzJSRkFUyTxSBZeBP6HnWhq275VD18xrIJqhqqtPuWQqZc44Q8CXBDEbs)Tq8sGOq7S)Uv9RDTHMimpa2C(0yOApIa9KhPfA789acxfjGMb(OI77gLYzkxEfsK9A2Sog(2qdKzkpIURySFG1Ko4bS2dIrg)iq2pALIvj5AdX)XVwZIHCUUmLhzzOxydX9TSdjiEXFwxYdBRoyBdGQOBL3ZG915cf21Qnn5lZzBAsT0Li7VYMO48(Mn6cqfEI4wp7QzLYEfHbF20iY(FdIZg)GaVygPQTxn678gDF4gmBc7g0nEKTvBgyQ4B8gI5JPDfNjScRe1qgeDBzwhv6eeknjTp(j13SVRMpVLt3YhwG)tAsLHRYlyXCvBDgxrFrrM29zmopgzyC8fJlJ9WxmD(gwOSy(sIvR()jVsvK9oKrQVTyXRiH)QcU2p)RXYcAoAG1j2LFMudm58Nqz2ROTZGRh)1PYeLjI0JgWWpeFXyEzLMvX5b9oPtd1G(e87OwKoun6Q1BI1zFSpg(ycomCIEF8x61cokBqwwAKLDAQTZJDP9yg11)0OWhY8Q10F(K8Lyqy1UbMnsXhGDxyBwYjS26syVG333ANLqES2km8p7J(06eBknveVXjkqqERLknQ2OEnk8WhMOgOBgUEE1Sb3MWkXadCrbQ6V9823wat4USc)rKkdQ3xv)cuA983VnsmF(wOaCuqQg0PItBHmiwAPzvPAwDJDjBmte(YQzqdw3H9htxqg0DVQncQ42zPFIzNcc00Yy4sfcRcHYluIrjrTZUZMiNSetxLPJNHN6fv)j8K7GOGFEoVoSiyF(oLoFE6xkJ2ONnhXmb5pro5Ha6ZUDCuozockrm)5X5aQeXd85YrqryNgNdOsmuNkNsH)GDwCqt5ODgg2mYEMPXX(K4iMbthwD(yEoCuxCsBCf4tFTYTEqp9ni1Y0o3QpgN9gwdfoFIBEFoXn4v81FxTpgMEtDpzhdL(ByoDoTn9u5Wg0)OCwBqIUAYjSPDgOpUN0MEV4dIMFcDoByX8(8D6A(8uJyXWRIZuZqS0fIJ6N(tutPD7h9Zrt9(G9J9PNrWN494mZiTLXTKFN3q7UPtSl3Zn0wt7r6(a75ZUWqPtd1q9735JrZoAD2Z6dVN1qCQygOLuqAy1qDcye3TJJ75ErG)FepTlAcgyIWJUzXM28ytyG4KBUzYONSfKYWBjpFpoplml1r(uSGxoy348X6SROl)ite5d7jwrCxE6O4jUDpd60xJoDksxnW4ZKYGdyQt7bmPoDWah1PVdqIA(49rgiuNEkb)PkfMdhONo90dQt1jsDaIjnNZhxynD6HgmtNEaHW0PFGaUuzYAh8LowcZqJdLgcsPvR8(8bdAsltHyWbK0PNUWq67ZGU4YldhKJo9Wa0OeNJdg8Iwr8dbOIwr9EaLOve5WbGOCc6Hc2qN(oawOthaicD6jfWGovgCGsREXKMnPceqXY6w)s31ELY1SRhcxDY6QtjNOt(PE7sKRDIG8z5Og4KgNHLlVWRos4kw8uGNY7S)xrXwKavsZrwPKHpcMagtOALDzbP(L9ri3Kge9GVJwQUfIZZJ(QvNDKBx(LYfikRqlVLVnEekpNbX3s8D94pgIySJFpP53x9cQqH7vOUvxFVBr3f7S88FvZezNC2XJVqslJXBLm3XFDI(Z)QOTzYRnnoASokhIlgCDJsRgARZYLx1fYxZ1rb1VTtu3jkkGm3mjFaOWikEOfgnw1jAy8yrhK)0IjxQYhzY3Us9XK4cS3oB)KjtEvLGk5TEv(CJN9t36hUyIUHFnZfRrmnZaWoa1JnZhf7uuJm9KTfp1o00tfUkhknpr1PXwJTPkRxQQGoBmFyf7oer7wrLaHNvjlx)ywiLFYsKDm)gX9LfJ24)W2uRIqk3(15Q4D1IjLuuA4nDX3L0)tfpB5gruDelQ3gurXfB7hAu0i76T6iTlZ2AUO1YsgWQeXKHNQ4mcBg6RfNJMVH8aKZrdxR71Sw(s8VEPMNYuUf8m4ZscIjm2GhtytZ4)6Lyr)430TAFwq5rohIpWiuEX(cE0Whd(gGiX)hDHCtsye9p(PjMpUnv2NSvxg5QBQiJEnng1gA0yqAZaSHI0N5rp23Pwxg5Qe)J5O2XCAPbQ(GoYHN56sPhExLPyklBWrnVr(g4cjfvpxQVTqRKnL7dJqHh0ySFzkKxGu1N4qzXrMLNNQeUKRak(8gWubU91xPsWFCcAPAimt(DZHqFrSfB(FzfkAf9P4Fkn91dr5qVCrb)B3yigR5SeScgxcjh6NazprmCE73cr1ITdS2h9SxSyRtux9O07PUStmpGYMcC1I2Fi8lkUuU0iVKued0u5FtghDRXVCungij8lCO39dDS3B74Ns)9jg16Pcqho6wWJS)0qzcv89oD2eAKjSz58hB1VrEmlVs5Qd8sET2D01rBvA01x31HMXJll7(6VoV4RePOxm3akOqZyAB3ywD3tGNpixn(HCN04ZeYV37m7e8p(B0Fp5l2XRv)hRUJBQc5Mf)iAV6ofR4bum2p1l23E1DQm1DFMvV8Tum3QBJGRsblRHMT8vbFNTqAwbCWnqTo6dXI(fdTOvRm(oBvp6(DDYSEJPMv2QLNnRgywx0WSwAg5xXSMHS1QuFThMS2jrt(QenPCbfZ1I(SuAhh6oSRLcMN0v31aK)Ww0Kn6x1aDEZwjh0bpqn)EmKSLfyR)ukbvyixlfG3FuTBeVu2ao)WwGadf)adZIpfgJwf6gDfXUJ9bDh8dAd6h0a4)WcQAEsvN6kRo4auvGy0oO3shAe5V39WVMYigH6FxN6W3K(dP60ITkqJk9l6uPYTm4qQogSHfAuJ)Se1Gh2aBPgOc(ajS8Q5TmFjd4jB6Cp)cW6csc2HVLBQzqAIdLh6KwAdkuNwJQGTfwbPcVSCoQoBgTu67csdQ7CzOsbAMbbB(lRR)TubWM4woRCOrDWwJauuv20CiQbAEdGvqOqbESdQRGhuxrpivWhuFHJWUGhH0rgzvqwJq)insOWlwwQrL7E4ayMkeSbeOcBjC9rvuzjn1rffZDGbAHhlulSl2bPzAXhPMFp(PbZeaXqsDYTZIH5ACcGIHYd(tnxYYORZlSHyfu4tm06KcpJRBMiz76N5PEDInq6qQgB6o08XUQ4cNbHZOk1eilZZ(SwjIlExXcXpgRIETS0FX60Bjz6hmmzaaaYzJFFqirQPPzAYLMMQV12H34WUXjnOjsnpnZvT2N0lP6(5M5nzW0rZrsrQKjlZqkMNmaIWrbx0AcmAOiJ2NgOrd)dAtb2OrhOLLz8a0aPtaKX7ShWbe3f7yZ6UwwriDFx(o7X9XXJt09XyazK69iRMSbALj6oIAAXqCW3y74mLlYAAD12cLdtHyK2eWmRSksZWYrQijRGa2BuH8IDvQ4F2bcEhFvLErxM7lYYrxtmhtui0JyaLPYY(vDJ9nHNIbv4cGWHcKuXqwhrv3fdtedz9Par8mP9eQ6VbvtKMvAfep2tvXeWIKkkYYBsBPZTqyeR71SAOnSMwQEiDXyn5)zIACiWusQqlDnavB3xBKyX9)JW3BKUBR9pkIcKNKYA5hnkjl7Pdmkxrpewqkf2zGuJC4ReW5j6cJmgxduOu2DSM4afDzCjQtduSetXqrZsQBHkAgvhDl1t4MOCjDuqchQHpL6jDVr)sISi9KsYJroYLf1SSnOIjryAgywwctCOWeVOPh6G6pEzseZMbTB0VfI7DLq1lKH0mtqQ4zFr1R5Za2Y2B887lkBse2MXDBy)U5yz)4mePihcMgI1xNJMCUHqUPCjr8fOsJ006RGdtjYJrOOjoIwq5CZGQnTdlgCHHYwzXDXqTW254ECW6tQs0m0oIRTP61HcgqPYPMwgZpgRtohojJHqO4qekvWL3rzgwFQu46k2HszU0UCwIgOYxOScurngvrPSSzGDvduO7gYao8WOGkahLk1AIW)(4ErtyuwqEU0txSW40tvatPuUjliUYDHPB4xkLFspdGna0uz8T1aBkLRs7kstKo1q2QhXtPSvAFryqGQg(LxrRiuOsPU0eJRJnQAyr7bWukZLgLRgOPEy4T0tgUacOAQ3B3qvvQWiRVcCiwQoPOQdaCiCkL4YQ)Vc(u1rB2hosVXHvjaXkTGuz9lOjUjkMJjI0ZAM8RiiZA(NHSfb)fxDx(3tvQIwmlTir95KLm8G4kvun9l)LHYRygPAFbEcn9vgj5HVvLuDKWvQb9RuMA6jdwaBy1RpnJSP65v4RX5PObiSOCvwiTsORKxoi37aaNSu5Oz4TkUwqGUJKSvkf)latKiqEdPzvPiDkTI)kazw8niR)OmRjq7e309AnZTMw1muQSXsmGMTDozfUxm0fIWEHoQk1vQ7ShhxROCVz4r(H0IrfKVBwDFTUIUJ9g3AvbCTT(7dMaCBDe6An0KxHegeRSSCBnmasnPcp2WnnJ0xBUPrZFoDGa3gvNMBHkMZEfvBLEQ6yvKvZcGgGPWVc7whqKZLk(Ysqh9lJFqHuxk7LMIUMD8QUhN0okOERGQte1NeMMBqS5qGl22c3OHnSR3UpdmQyll9BSbqZfAdlvEHSKQvvAUjohvbGfoonVQfrFxvhsdwDE)0oVFAN3pTJ1(bDE)00YntnePN3pTZ7NgvM7v76pVFA9rYoVFAN3pTdO7fnHXZ7N259t78(PDE)0spVFA62pTMivykYoRPi9A3D2jaZtSC2sOn91LgFc7emxyR46UiPRCjGZV3TI3RQZJIn7GYBzrPWaddSF1bWOAQ(9ssb(okdk2eqIc2wxWjIgG3Ad1V4rh1FBvor(vZzLIUlHk89EC7D737OH7h8OtOXoPGZvt627XT3LFTJoYtjnq5hMXTu57BksG0Qrh1Bo5r4h4MkpSgFku8B7CZakCY)W)7Cd2kC12dC9ctF(DUHBkh3hChNaKkDpQpQJ0eI9e)VTvDAKejzcJIQ03X9(CojufLujWyPur6HpJXktU3Ju8ZwvwVm7qNGk7MTBkF)o53L6ZiP9zK0Mf)4msAFQRSDbjTBLhlIa27eaRjTYIqH(Q1xet(rlCOvSwKWz7uU6vGXRCYp3IdTYzqoWTtPQknHxHofWz7wrD206E(9VFSqu7Qf3LEUrf2v2wzqk0Tdp8AJ1xn(Ku(8H92TsyXMDlMv67foBRRUPZOWn67DsIc3)4yY15mROwAH90V3wTMvlF8rFBn9Er4Ke0kvgZp5KhhU1zrgsm6gRbfgyxXCLyHs(WGw3TsLr0yfEjdT8R1xr2sGNXT7pP1Gx4QiCu0PMa5Tp3aXeXt)tmaDBY6UNrW7YBDgbVPH0pJG36fHZOPBNvl2L7lA6shOpJG3)a7bCgbVp7XzKAnGECFcrW7))n6j4nj4QqwTJEcEtM2jMfQGubiJEcEt(ELrpbVjY2)rmEJrpbVjDBghvjrJobVlbCDyzaA3F4rQzNzozwxcA4w(a7(FQfbz1HfhGd]]
)
spec:RegisterPack(
    "Destruction (wowsims.com)",
    20261204001,
    [[Hekili:S31wZnoUv6Fl(fnsRMil72QtYuTCvz39LS7Klv8u18MOHjPSymfPkEXU9wQ8V99aqsqqI7KuY2Q1dzIBrIZnCWbhCaWhxD1QFB1DEOm)v)9RNF9xV6653mF(vRUl71D(RUBhY9j0JWFeH2c)3)B)0SKC3SG4O3UF8lXVKgSnDMB82j4x91WyKhMCpKheM9xJw9GqkNUZ3D1D)(F5F9R)J)R)3FXRMKRUBtGNNFr78tDvXVF5T7Z24)29L)2LRJt8F2p5T798xJYdZE7()Y)8xF7E4NF7(Mujp4sSeKE5lOKWy3NU0Bx6Lyj2l9sIWepJ8VM9VtJJM8ZaFsqrPHGE4b)DmMVbPVDpYZlo6NG)4j)xtNbmbLH(fbYZ4)2F93aISjlBx6VC5LpgKTj)bSkCzRxDcqtqSr38WdF5M)01ERx)NbY(RWJcdIEeirCEMxmwF2LhgMc)akcKiV8Oh9JJabjpfShH(OKiSKc6yXBTZhOQlkXVQfB8rHzB(diq)HgSffHE7(eF3yqgEf44)iXlicL8AjFaBi6zmxH3kDlkm8T7JY3(aw1IxdQD8VHzYlBcc9Xctc6b8FKHsE0pdA8JyUNMNMHciILN)d5Rxxkjeze4tsqCsqwGp2o(Vqb4xdTfC7W9FHHGzQSZExqeHi)E8VFhy5OTel2)Zq0RyHcSSpGTJG1iLXCSlXpnnhRWeo7ghbD0aVXUeeAN6h67s6JJ3TloYpkBg4tNeVguSv3HiEpPZ2HnuygSSWk6SohePWF2liDhiaoGX25bFqKx(L5)CW6LfV8TZhv6Sv((oONrbHet1)dhPNU8YxccdDYIDaj(5GN9XuQIaOq4hOKlnlNysKtL41oG(5aozPON8JKtQQ3WPY2iKMWWs0oFhuswqAMCITf8M2c2WkIn6IQNSbL4v9RH(EJWUdZAq1zEXVejM7PBqzz(joU5jPcSkQzcUpc83Ww9ccmlFxXtAqwfSVOppndCp(zW)cSTRDE01B5vyrP4HZEkcA(OY)Xo3SVTm1pldgbNoJP5of)9io)d1kITIvLBjRl5fne0btaan0zxm(zD10utHb36iv4AAGU5qzGsq7c8Cs8F0pYpbPvo(6CwFBxuKtz85c3vEQPWNfADuWdGq))53IOv)mi9j7s9lOnZVti6i88dZ2e8T5Z(6I)dY)yl676zvlfArx4TyU45JG4UUXbHoWC9(rPLbi17KjQLsD1QFJI5YgLf)4JHGGv97P1bHXHvCcGEjemxSfsDh8(o(IvrF3WjiJgdtoa9h7RE8UN35un98ePX9bhchOfEcfMMt(anep1tzJksLGgOVIoQMLjop0bIz8e)mmJRy9E2rNqJ3bjtnPKjvnxLtCcKpe8sRp4wBkfiCSkyyjthDrrFXhgNdvtWjpxRfmsXsBZ1c3jaI5U2HCl7uPuR69CsrR9TjSyA(2TWCAR9d3KhbPz0MrfpFe7WHGiiH5i3sVwOLqIEOTqA5Q8AlyZZXbEVGcFslFkxor6O04W4AgHNt5Xx1ZNGTCwSsgqi1d5jryhTIrC6jxAURB(d5PsOzgkeNrUNp8pcCDGLLMnZpc3P6jKF57ul8rhdM5MadGQMHPi9mn(yr((EPSny0ffeEgpTM5)DF38mfJEXAkkzBmNNqfBlslU(9uoRlPx6PGizeRsszPxXKymSbtGI8kgl993luSKmZGlSIuNIhaJqHLKGluXs6B4SoWp0JpJuQcajU5)9SCuyJPJkIAjnyK3wukmqo1XDd(fBsEfZPSoiH4cuQ50FBwwWwFNuWR0)w(NLGEggxIFL6GM0fulKzbGBmUGfK8jkwX9SQFdVOhtitHLBz5mMpehMj2UrjMF0JW8SEnMOfx6e3MSux4(c(sNIeBhmKX0zHkNuB0fpeNMo6IIoZzbPoK)nvskZChIj)TRzYNVyUgyALApAQKupMRfzkNMJvkdIY9DQBQHQA1KBfeSC(TRx8PXeOsnFimo2dMvo5v(bKCPqKGCdqHqeM0mNxcIaVPrJzhIwLX4(XgyxgFrTSgNK5GRSvDgCH(WiSj16FPTh0)jLP0vl5YcrsvsFqMEc9ztblK6IiZuAt(nhy5tcNGJQXKQMuvNj)qsDFsn0HvGypIUEnuAAWJq0PI6YS8NQO9pnQmMMqo3ujmpEdLyWtEkeS9rW)7qOgS0NxvyFAVvLx8rpDOuJkAZRcvpPRIpjwdqNQPlnqY5gDHI9vS4M6qsOiIiVb9CSBRbTXGxvs5yfzznyKjKt4kgqo6IXybdwKKxC2SgsYTZfLUtD)BC06q0JjLtXBGynUmN2Y5Lrrq0SqitPzqNXtlxSFCzCEAwcfzU1o3He)TqFt63w(Lj1HLy0uHbyS3bGn)fduoPszBLchRLoLg9xRNq7cd1jiCBznmeXHLZ7Iox0ZGxzHHAnNxvTaoIrpOZWF7YR3R2lOlITBCss(o8tnuSfnaPkacLwCDHmpQrNiZVx3n2U3PvJ7w)dA7UWG1VwU1dgSGcJ0C6QGQg(JEmo61Y1bvAwA(iYAH4BhSu(TIBg5jsAfjyJ4Mv8OI2Xhadw3xLbHiwQveHpcwqR3RLPF0W4QnfRg05K34BVRkZys3xH5AkJmKcEQBrF3P5VDDpmGu)ISeyToLtM5h5VnWhiC7P7yMSRwcxELGr)K8g65qCdnqMP8c0Dbjt3nnjeVd)F7Q57lxYM8Gw6v6o4S8GpmKl5j8rm4t2AwQLCTrm(8VOSYUCMYXuMIgnDMi3aY2bwM72Hjxd1jq0f3VoelxWOXQYDiyq5PAuEr7BbTM(Qcwx9md2KMluyxR3bKVmNUdinYqaVzjRJtkkc2Olav4z8qVzxnRs2RjmmUklgVz2G4Soim0pHsQgB8I(YOr2uTbZMqFazxeP7BMbMk2QOjW8r1UYd4vPvIyidJVTkX3ADcc3dj(owUbBpPT7CX0)BlwS)IIPwG8(N3PvHrDWAULFxnFULJtlep4)llT2Ix7(SyUQnqJjOvCSP1GweNfT2UXS2O22pbbMRd73pVkRJMtj1l4yU4JccPvtuMMtnr6HzREnXywtYy5K0qkyr91nT7Pxz)(NCUtGTtGLO9PxOxXouwxG8SyhuwgY9PUuvaJkJBwC0J5(nQIlBYOsmi0LJaMnCsY574RBEbH1M)mTb(FFdkpf)A2kmSV7tbKL(0wAQjERTiMtEBKoLqTrzGrjdknrneU7M65v7CTnHv8JyzgEwxwV5DOsXgWEBRpRbKKMJu7c2wSkzb6R8A1A)Y7nraLTaEbIMblgx16(v6YeSBtmFISwOamuqQg0PvLzHmWVMkZwEMzlyY(8Emr0RCqTCoGEepPZCS1eAc5LqIrirJZ1X6y38utNWQJNVJMRr7e8uDiqbpDolh04cNENGJtNsesPTWZTbFsLSNwJIqa9zVaokNAdoLiH9SACavIKb(mBWPi0tQXbujgQtSrLWFWoNgTtd5J8PZqtM2FsptgCz6BNB5NWtKH61RzJl9r4CyiyLo21b954uyqRXY5ZEX7ZzVq86b7VR2NdtVPUNwEEl6V5J6t8H(Cx07Guc08pNN6c6WOtVZAXPZYNk7EnFxmgYCh655QyiItly02j)PQOYU9J(zPOzXRoFck60jOGZz694CtiTaXwYVtZ9xwWcCpFgjm38niNrcnBAYztVHM(UCYigOOdcwH(qDki4lt9X9SpWX)pJN4bndXmr4fUlFMMXRjmGFuhZqmHNUbnvA1aMQO(M2rOdZjzqWcMTuSEpo)cuxHJ8Pwq8AE6gNpwNvb1zDyIaB05fyag)BjF66PryWHrXP9a8eNoyqM403bGsC67b8io9JeOiQuyoCqH40pEaGOorQdapN5C(4c2Htp0qC40diWgo9teCgktw7GV0XsygA0PZqOlC6raWcNEOGPWPFCbNW3NoD(PxgoGiC6Hb(bNEibDWPhuOgC6qaWGtpcWk40dpyco9DacbNoaah40puWf4uzGeiz1lMuTkvqdOOSU1p1DJMunNDZq4QtwxDk5yDkiZFBQCTJh6)Q61aN0KCr5YZ10rC)IdlfyP8w0)ooXbhOsAoYkLmX9GPGXewTY28WSGQ1PxysdJFmWvlv3aX5zXKX6trXTl)s1eevRqB0ybVcHNZG4BPbE(ShClrSJDJnz3C2sQqabsyDREb(3kCRqZlY)1mMuCMj5pLKT1IRuFqh1Osk7xk7raYw3F0K7lVQlKVr)TcQFRoQ3SqIJn8axMVBY(lyZoJUD91XW1y2ex2ulmbUXXH4r9PneC(9uF0yvB4(4X8UE)HftUuL33KVDL6DX)crTgSitMSxLGkPv7LpQ7LGSnbrlMOZhvZO8gett3MpkHSMAuX8AJLTno1ND3M7p2u(FMbExNClF3HgDRoF4gYdRG28Ca24jyrYmEwNgDZDXxk)KLI7y2nF7llgTo4XnzoLh00B)6Cv8UEAMkkYYfrhv5XY7HKDeLf3XjqSMmsqNCZEF(99tdxBVNEtAKgJ4QgRiadxLFf(USDp1hZGML)LVZWY1JiAzoM0dxhQHZyUV8KEi04fdgpk)NPjrHLIVumTpmNmowgCBxgFX4Xg8ACBPh7LIHgaKDlbBCBtkCRgI7TIqErVyiA4JbxTe8uaqUgsjrum5p(PjM3Vnv2nbQl9Cnnv4EV2gJgDnAmi20bBOiDk37rV(tDPNRw8pM9AhZHLgO6dApN4mSxQ5EyOmxtzPfQmxsvjmErvoWnFyXvByVIgYNWZ3uMW7ebYi7PDTTMv8mHQg7(f3Uzfpd3mCJQts9Bl02XmvXj)TBDkY0PJPkrtOtrmHXI(8giF901NtJQ1sp(c(fymzF711RklC5kGI7fIivG5ywOujypDhwQgCXMTEi(fYhyj(QgrEeEPFDXn8hPydSntFfHkpPk1YH2U2JyqcRfFteEHRVRNd)voUwUOi(gnnedKzSe0s8Su2DRPRJou2BlQZUAvQ)j7V)gLf(rXqvPTsWIp5UIaWsIr7qUbzOm2UoQTBQAmR4OBbVAXNstOI7T2ztOrMqXvNYw9ON2GwPHT8Qrdw9XE)lqwtZDJsL9UBNvopdRC3OuPDDOLkn66R764GXJRQ321FDE59qQSoU38hNWxixBRK7Q7EgcZaYvRpx84n9if)vLNANG)XFN8zRVCF0x9FU6oM4s4hw(b7gEfYCNqJtcY8tcG)sLvT7rS6Z8Mkcz1X(kBJzTkdm6gArRNp9D2QQBW5hdZ6xm1SsNJ9Sz1aZ6nTmRmMSJVQBZ8Qh2jwhYzwR9nRAZQ7izVGJvaDblA1fqFBQq1SBXwd7G3RiWuI1JVkrpQMAYCTOptk3XXoh2zLbZt2Q7Ab)KIM(TYMX4fXA2Q4GIRzirbBFHZQfTghjtrtxvjb1OBOLcW7pEloIvkBb0KIMkre(scgMfNegdrb5TlLKUd9iDh7rSb8rAbjLIcPAEwTF0vwDavPQaXc3eolDOfi)9EBaBOm8rO(J6uh2957qQowSBJAuP)KovQAxhpKQJb75Pg14plrnyb0sl1a(B4rnWwIz5vZLMWQbuxK9Hhy4ma3kvedL9nxDh7bhf)E4)JSj9zohLwQx6GaZUGbM9femjQQSSlQZe2k9uQ82w9gE8W0saXKO9Tt0Oz2D4JTQL6pNVATOkfJm7iizsuG2jou7PwTJlwQaIgawf9zOXltRbAoIkBAQdn2G3bWkOCFm7ksG1vOatfwGXhV0oG0SliPjPNrwAnni0ps9ek8ILMZe7ax2ZsbX3MdLnXlpS)g0A057DdMnLhlGyUKMpwxJZjWkicim6KorHCtlWCZUflSD(D2vZ1p6lLQfwCskgs7Slpnx4yPZaFTnLvTvITrDTQ6t2mDc1ojYKS8l7ZCccg72va88ZXSfxllpvrvUTIm9dq3ma1kzSXVpW6jX0ild4672)WBCOp4tasF2geancRpjw22jA3a9bWl0FUzoIgms2CaaLizYs0KaptdGiOhzf5SQcIRV)Jh4ksSEYs9u82z1rtyxGRYpPgvr1GWu0cL0Hil52UVhtN7rA3J0ExF10LiRWPduegYMCzAQSmqoQDCMWfP1YKwP)cO1uePnb)8QwHKz4pkrKKLtiTf1OfAxLk23DGGK09Q0lsK1VOUCIshiBIcjCxJjmvwcqQZ63eEYpyNzGndYLsedzhscn1m3a5GqEzt5RQo1gq7HeFtjYPr11PtsQSsriqgnPQcQkHbrtKoRun4L2tvXeyqLikYIgRDrKwim8Ra0SvtA4Q7W6XnTJ4BwMxMOekqXucN74XyziyTSO9sNkvhMQUICwDG0hq5Gul4m6WbxzKjBPmUb2MPScrTHZmsQbsuNwGXQiftiOSsCWvrZ4MG0QEc3gSwj9cs4qdywvpP7niUILfzZuKYc1tYLf1S0gWDflmTNxrwsymGjgROPhbS6pSVIfZ2tR0AT4y37AHQxaCQzMGm(JiHQMfqXNv7nEb9fSyXcB7zqAz)U5yz)ymezcoReTeRVoxyc)gICSYLe(gqKgPlvOgvxLipgbgSIXofcNBhuTTDyXGlme2klURiW30oh3JdK1suI2H2f4ABQEDOqZwICQPCIS9X6KZHtYOaDRyKULi4YR2ij3jOHEkfUUcbUeMlB9euqTv(eL1yJRXGJlHLTdSRQJsyr2hWUhkfuHBUePwte(3h3lscJYcYZKE6IfgNEQc02LWnzbXvwH(UbdVe(jn9(w4YRm(An(8s4Q0kT0gWEnKT6bUxcBLwRfks(QHFflpKhrFjuxAIXnH4xnSWEC4LWCPr5AG9VhgElTOjCa5RPEVDdCGjcJS6EWa8U6KIIvI0cOEjexwLmQrbyD0ME)c6nCclbpHjlivwLkAdsN85ykq6PfOEVaagU4EV6Gb7Zv3vCTBYuu2APlsuFozPdpwetevtVpPuWkwKrQXf1IRqYYijlkeRKQJ4(LgiymHPMEju4G4y96t7iBQEFf(AmEkAGCncxLfsRcNuzLd8ZoaOImroAhERMRLeO7aICTsX2GMxFrUk5wZ)26K9yKmVai)C1ZvhxzMFrOLSD(fLEeuSSbZEUYVkT3V7Sxmezr4ULxQaBaP5UGsZezsETzvT3rnPr7yvcub(dqLMRT9bbVMvbyZwFJwjMD5HeubzZg6kvJceyRSSmpnmwwdPsIZG00pzW84gDVY2x(9huuHMiRYcTxV0oHsQa4I(yJx0eXxwcVcVj2dkqstyVIjegU7ZpVq8b568FJSKWvVnCnCaxilbznBOwtIyZA1RpwCdaGvt4USG)QQuGjUy1bH56m3RfkRx18I4V6827DE79oV9EhRTN6827PLBMAiYoV9EN3EVImd7ZUhCE796JKDE79oV9Ehq3lscJN3EVZBV35T37827LDE790T9ETXxVmbB0NI0R92IsbMN64UbtBsZLgFcpXNOcJIl6q1ZkQTxk487Fl)ZQRmjFXoi8wwukr3jbr43ViQMPFRTuGkHYaqmoGKGwpmgr0aucBO(uFDu)Oc9b5Zf1kfvxsOW37(T3Tp0xd3x6Rpq9DYgTZr3E3V9U8z(6ipK0aLFy63YKVNWwGU6sbtkLFNGu(Hcs9xkOU9PcQhFRGoMFSG66xlOU85csuyxMUVU1hmCFqGQDXADz2ACcoKl)d)3fir5X0y7Z0lm957cetGvMRmjJaKj9uwmiJN7MdXpydkBCPhT4JH3XDW4Wj2Dzqk)OiZslOVdPhj(tKNjFQ)en8w0OrlvKEeoWyLPiWGuyBx1YwP2HoHq7TRxCXo)xApUsvs)FIXS8rSs5zaC)maUFIIdFuIRba3TYJvGa27vW1qALfHsytBojM8JQ8qRywSIr7uUMLqHv5KFS3gALZGfXANsvxBbwf6m8UFgE3TdE3TsRKkDTvM3FWCxZAwp9a6DRewrd74Z5(9cu31TG)Zq(UW29HeY3)XXKRZzwrLcguWFx0kV7OTN6f9Pbg4TsLfOXIq4Roj)hhiFxFKYZac)P5crlDv4VDmYUUoeBZNbaH3k(lyi8jmYVBYCjNHg(QhDgA4jZvDgA4LeYBqaU5txmZMy9odn8dRr9m0W)rPh5)FJE0WJInd2wi8QiD0JgEWT(E0JgECfiILgOu8Ohn8ymc4GDNe1O(qwUuCnKfyXnsmJ(a(gQdW(KrpA4jQUBsKD)dK)y0JgEIQQuI6OHVeW1lMbO9XJhPMDM5KzDjOHB5dSxLPweKLjuCao]]
)
spec:RegisterPack(
    "SM Ruin (wowsims.com)",
    20261204001,
    [[Hekili:T3vBZnUTX)pl(nkYvxLL9zFn5g7BMK(F602)PjzIZm5DIgIesIruKAiaTp3XJ)S3fGpbccqc(GKLv4lAZDIe7ty5If7pG9MF58FB(9oikE(pD1SR(0Lxn76zZUC(90N3HNF)oK9g0k4p4J2c))3)FE9HFnY1)1hg)uWte3TKP2bBpN9Ep7fGCy0ArKRh9F5pFHsYs2HTNF)V)9)6p(Z)9))pJwU0Z1M6g4p)(1Uoo44HHj2A51NF9b6A8RpK8BxSmie)io81hCWlrrE0xF47)LF81hGF(1heirK7fmwtU4juOxG9MlC2rUGjQoKliBTcH3Ak)Vo9pib(N)bGlHiFIhOboWFoGXvxYRpGCCc8)g4pSb)mz6Rp8)HOOpRqAg)F(x)gqK1u6oYNV4IvU01rlykWfsV65anbHgD9IfF86V9kNLl)oGS)i8ipx)vajcIOobmTzxKNhb(bKpiror(RWb(GGeraRHhgf6ZKuqjJFRDyGQ2OqC6iwJrE01)veyaGbSf5JE9HqSDaidpdC8NdDC9rHpNWhWcIEKXv4TiBrEEV(GF02fmvlyjO2b)gJjpT21dZeMq0c2FGIcxHPWGxX4ojIqrUCXYbViA5YejHlJaFcDdcDPUyMD8xrUSxdTf82yZEEEGzkzQENRpNi)EWVFpy5YgjtS)fp0ZmHcSSly2rWAqemh7cXesetH5C2oWNgga8oWpH2eSh2MphhSBxGp2Nof8Mddwck287rCFtY0DmdfJb3fBfTwgbIK3hCCj7abWcm2wlWGiF3hN9b3L3f)YFz2OeVTK33c9iY1JBQ(3Li9K7U4jxpplAGfiXp6(iMrPucG8GFiJCeAe3KONkblTa9ZcCYiOnyF9Kk9nSsTnkPj8fjAh2cfsDju9eBl4nTfSHPeB0zPpznk0j9x9WoJyUdtlq1Pobp5RM7K1ikfhAzhfsuyvQMjS5iWFJz1JjW0ODXpPazRG9XZ5ek4E8bW)cSTlTwz7C3Lmrj(Ht34ddFuYFzNn927iykf(cMmvy4wX)5rL8pQwrAQyL6wk6sEwbbT3eaqdT2fWEwBnn5uO3ToAfUIgOR3xgOq0oxhRq8kSpoevRC8PzI(22iFRK4ZXURLPwf(SWO9Dxac9)flr00FgK(WDeCmTf(DorhXwFy6A3BNn9t38x4)LTOVwpRKuOBAdVvZfhmcI7Ah46zbR0J9jjbiR3jt1i16QL)gXRLnIgSALhiyP)ojpimlSILlmlHG1IBGu3cVVdVyfp31FcYOXWIdW8XlPpE3J7SsxE(CTX9bhclyeokfMIl(adKT0tYGItLilqFkDQAvMGipliMXMYRWmoL1Vi(1jm4DqYuNNWK0HxLtCiKpe8sl37w7mkW5yAWWeMo6S45IJgNJQwGtFUw3iif310CTytcGyUtoKBYKAg1sFplcAjUjHfjrB3cRPTe7ToYhsZqMrXpFK4NdU(qcZ(2jETWiHe9qBH0YRYRnMnpg468eYBtT8jz7eKrKaVGCgXwtz1Z1Zh3TLSyjmGtQfrH(mhT4V4QNCKiB7Ofren0KI8yzK7GH)IRTfSBu6uSpBs1rj)I2vTW7FiyMDi8bu6kmXPNvJpMpg7qehWOZIj80Y0Ak(Ry7iAfF9Y0uu42GsEcPSnoT483RYvD5ZsBC91rSujvKEXlIjWggbIZRyS23)fLILMvgSHDKAf)a4luyljS6tCx2ByT0f75uoJ0mfasCd)vAeYRWYrXrT0gmYzlIaFitSSxZEXIKxXOILI7sw9zrGhvTmK5hG9xbRz5uyrlwziS57zX4qNX8nB5g2ctgY4Si6jlqm6SfbeYOZInmtDjw8)EMKKKfmeF72ReYnooUneIo37itsY9FLitYsgIsPRFe2kFOgQQPluetWK1kU6M3nMGQuZfEbboWkCHpx25U0YXHiBxKh81kHA9KRp4nnASO7EA2xVm2a7Y4ZYL1GqQfRkr5zd5HrpcjcL9oj2Eq)ppj9OCjxx4MmLedY0g07nfmwQJJYLrB(VzbBfr5IfzAmVceP1Sb7XRHcXqhwfI9OS9(Gie3v(yN4ACC33Ks7VzuCf5MQKZfvcZJ3Krm4jB8aBVp8)2hQHi9lRkIpTZQYty0M9LAKs7YQq6tAR4ZJ1a0zPBi2qjV0xxOaCfBuiJvXRtXYnQTmk)BP8pFfIR(L7U6LKCZswte5drs8Gv8NcgIn3DZ5TWczheggTJ9udfBvZSPtBz0AAiEly6j3ExAcC5pIfMkpXU8FpF1GXjM7xup47M1gffTDhShMNtkEQbPezKMNLh3cKp3JfTkW)5Km5smlfFepBUYJd2mYw1dJ)enJAn6XaB1dl(rXJRKRglZ1udcxSQwru(iiLCNNtc6xW4w7cBfOZjVXV5UQe3DRdsQps7TojIKaXABuuxyFHmea7UWKsPsXhYEqHOdz)Q(ydfgy7Im0q1tLJOhdNYBVC2lkIRXDquMYujRcF(5WQ8cX)TFgsVlr8iquXTOVAv83UYqtKkpGSyq0qy3mmb6rmRClBDXaHZJmXZWCuYZDcOcMY7UuXknfSzTC5ednqMP8k09kM77znPfEalGTYJd3Wqz)D2wnYL8AxY59)EPsMYfQIsCKL(EHwfUVPvaqHx8P6sWQklEwjJRk6w6ZmadGZQWUMxG9polRa7fsFJvl(LbHX1fA0zGk8iZTE6LttL9Ccd(S0agwPG4S01ZdhMrQc11V(kljNts3SjzpGdsvgSmgyQelSKcZxM2LC(HsSsCdPxWxsZ6ixNGqPqEhJ1BWEHp2D2m6F7n38YzJt2lg)itLuF8Z7KRwrSLUC2Sg(fBSGc)hkj32N7iDZSQqQryFSbbMwGwvCEScpHXQTwY2ufbcZdZ2npnDrpZgXtSntZoKb8hEELPe08kzRYqD2yrEZxE)0W0DEP8uehB7tuPJEMvwCGiAGfIsr2BAtPbmQcA0a)vr4cfqtmHcngKS8ebZglrNODLlzzmHRnhOSbG)6AueroLwtegX3DJlpNuzPjN4siDvsElSSTsTPnFfAIAOeyP65LCX9mHvL)Wu4RW8A7nR5BbXeURBtgkKkd2Brv7nPf1ZObkqPIyOqdAvIWnqgkNgRzzeBwoQ1791kp90eNAy8WsHAvYlLeJtIcG9UmWoIyAO0wc6BXSupbH6vHcE6aWB2NPNEW6E6uaImARem3YP7icHBCiGUu(WdcuULucriu3NkrypdKBjfjd(29Os0xW4Mk87nWBRoRUMq(daKTkscS7ZHhFa2MTtSbyAFBGPvDQYD3v79HP3u3tXTY0DBtBHOnvAYqUS3eLJaaA7OYPYf89c8SkI1BcOSnZa9(fC2oVuOcn)icA2SiWNEaYE6SlOKP3kGHTpwivHJ6jpiSP2T)Sd9AXk9ma4AhbCTKB1BbmRARRAd53jccH62k(aKQAmy9dKQ9KxOInT3xWNwUkIhwqtlX)3JqL2dWgPeegtlGMjmO8hxcFjPewufj)3qE(wagQQ6g0oXUzqGQoj02X5dfWN9GFRrWDQnmOXGC27T)OjDOPhnP3A1rtEdAWrtElARrtoMAMrvkm7Vwy0KJVgxuDIulAymMZ5dBtkAY(U1enzp2qIM8oQnePtwBHV0Hsy67UkJHTCOjhGgn0K9v7fAYXBtf6TzsV8Yl9xdeAY(PTbnzF2SGMSxBrqt6Jgd0Kdq7aAY(Vjan5nO1)mPhA4ptoQAZpt01CF47EXKQSuvl9rvw31V0DHHKUMDXq4vNSE1PKRdCOSaCP9r3YvNgCMrGpQlL3NIfOzvNOWor3kWORl0LrmxkElXaYwYZf(qnms1(zklrL(flrkis5TO)ii0IfSw7(eQuYQ9abo2GJ234ZgBYRv5jamA35VmonOIYJwxSRFFCi9uYRStbxn8XGZrhq)ZfX(OsdVUdXOElArnLz8L1Lcw2A0NMm)yOi9(X4R6GxQxlZ5(H0OFi)OWavVtgEraRlyZZ5m7rwux7n3c7I)LKZ7oL6yLCuGs)f3Tywb5CCXF5UYdUg5qZfGqzH1RXvs5PDzCJpcN1jWQpzBJvu(zzgj(md4KQd214gD(ZQHbIBozSiQEFC2OLURwtTsO(x(0mfKsXIJPuu3mCDlcweOKCuJlwT6YsGk4rK2BF2V3OJDSoZL5Iwd3zNQnmAIfppf6sOL(sYPl4wfVa70fak587FesudEO0)8BWsNMW(xPdE20WF4N4)7)rYoCM)dZV3oesdl0fn)(uzRcqsR5R6cZyP)RPW87fKxqqyFlWedkiQsYs6aYVznnu(E7VRpJeLsPl5etL)OKkR6UnbgMBojmgmf(AjfwiPAMxqMAMVbgr1S9NxU2FG5AYjMt66qXu4BmuHJ3f47jLTUljft7)uxcVO6e721e)kiT6IqPCOzXQUIPy)TdMI1GmnBMYjo0Ik33EWuodY(Tzkv6WkQqFNMvweVQvnunR6kxXy5LZ0WZ8CI6khfpec5g9cPdvx(q6mSmfOtPgOYlOXPUB4rpVXN9Cb)MSHu0H5s5Cr0f2UWvlQhSrvEMMB7HAUTNQ595L2Qn3Al(mJCkt)5XKxNZCbzuYFwoVRoB10D8SQtifgGKikNPuFjIMT3AJUGtn8goLR1PdqsL7u6rQCLZUXxhQR8vFBrKZRsvG6c3dmE04s3omg5YjCZSRQCLocUOy6xLJB46uoBk04k8s6B5VwFfTRslNxN2DtMbB17PnyjDTY4LiroRYtZTtM4QuQ0xCtqNYlvHNEBVHzNiPgCLUYULwksvw4UDpqm4Exjmj82CX04Mg5Cntnn5N5Q(34K9G3b3vn57oudVTACBSCMPfoFyS9rpZmxsd(O38RWgxYKtinlfw2bOVheHMCjTkzPvei9L3S7Pf3CjNmBU5sOE)D2O1T762XTz88Yzlrm((UXNd0L(Cp5YY5HCMMAlns(TJRzCMZfDLSlV2SX3cmvK2KRmtAUSMDv54y1ORIEzJi)IT1wPs8D7PBpx1xFoUIjNrLHF5AIcPeIqot1L2r11h1eEw(BAHVFfUKDCXq3s8f2WzRedD7wsH4zYMKQAxwCnrEH0mdQyfx6KQyYDXJlk6w5ukn0ojm9X1ZRIuQ56rlxsZeTOIRShN1nosED3IV5m8xVFxXEE6CfhbadvY(6Cbqha()hga(ppeXaW)h7kBBa(VC6BfGwVro0ncH5E4Cbqld3Fj1Piy67p1PNona0YG8xsLYHsF)PoDe)F6a0(9c0(ML0BdN0pEG7NoaOFT57E8aOVXBw4uDMOcV4wUhVgAPAi2(ufG3Nky5W82xs1BiC(ufq23rfvLF6rpi(0EgO(gzXonGNVZR4QWkCeazpDau(t2T6L4mygO89XI4kCXpHXQNoaf)au8dqXpafF3WqMBUAjUfn0OnafFvFm1yaCAM1NZJbO41jsdqXxsHuIkhNPdqXpafFxeMbO4nGPLGIhwKcfbsTci4l1R64H8YyCHgBxLBNuUx2XJNRrDK6eVQumLDKxUnQkAguSd9wpHL7uVmoO7tQc9y36j92U2bFzYI(Srf6Zx6LLQzzt6SVmHr(ddD5ai0j5efT6B)zcdSLD6wMyk)rK0ElyU35cvN6UTMzcOLraTQH5M1CEBUXZTRDkyMWkNeMK976dL9tWqqvafQKy9PzkZ30W2gSEjP8a4sJwCnZBPVAKhJ6eWQB3lColhuv2oCtVlmC2QTQik68QnZX9W0VI5krnLD46zMRx7RwzmxoLd7xXCCDYz)jzzD5y1T5yUGxtUtWaDQu4AB)pMZCTzpL2rJ1VqzEJr24oJmNLYb2RAIsz5d7XPNmkuvttMl11eH)TX9INWOUG8cPNEZngNEAfTAzo30feVYko2UEWmNFA39RutzwhFBCZzMZvDrUl1TMnKT131M5Sv7otZAJZ1WV4nPvUDoZPU2eJl2FNRHfnVjmZzU2OCfA8Z7hERfn8sDXzt9EBxNHMlm6WAwORlxNueVtePU0mN46kgyElGUoAND8H7CVKwtZKMVHuTviuQ7sxohtfsFw9rFrr3LoUT6zX6s1PnwpA1vYt9MeRpNms)3iQ5IQPNnUY4xNTOHH98zo7Kd91SJcERyPXN(CLNjHwXstp)3zT(6k5iNKMUvFXEAD16rPFPq)WMZu5qB6yAPgMD96J(EwHjD96(Q5yFqBeWVjDOzHOFQp(9I9dGpkhH3KzL3SoND)16SpwMz03w(UwEnntMzEtAT2h4pPmq57Jzg19wWR13ps028T7ZUVTWIxchsjjzuEf(CzujQGvXfIU237167mB9sx7wygrt)a6A9D5SEQFElyg01hZUwFFmRZD77C2RU9zDTU9aPAVZ9BlcNZE9iLvjiDfYk4ADBFrnA05hEOIG41Nnv86UQnCXw3gJuz6nxOnSig3OB7ovv0etMwhvrFiV2gr(8Ix545diDoG05asNhkK6gq6SwUzQHGoG05asNCzUtaPmG0zxKSbKohq6Cp6EXtyCaPZbKohq6CaPt6asN1H0PCNeJQaZZksV2zlIamNyzVMrBEPcagGIORztA)t8gxp3xFy8)iiedzphxlH5)V)]]
)
spec:RegisterPack(
    "Shadow Brand (wowsims.com)",
    20261204001,
    [[Hekili:T31wZToUr6Fl(fnsRMil7ZrNDYuwUQKDRT2KD2KuXtvZBIgIeYIXuKQ4f7J3sL)TVnajbbjUYls(YOhsgF4L(gA0OB0GFA1vR(1v35HsXR(Bxp)6VD11Z)685xT6U0x2JxD3EK7JOhG)ieTd()VBlYl65xV)phJc9E9(Xph9CI)UKzUr7MqE4xcIqEecUoZpi9VeUATuANSh7U6UF7p9p)L)()X)Zp7H3ffgfe9WlRUBRVNho)1WjU6z4p)69PBXVEFX1UCtum(jC8R37H3GYcsF9()0)4xE9E4YVEFt6K5FjrisU8zuCqK7Jx6Tp5sIq7LCjrECsOVGZAYZpJEJz)RKOWj)iWu4AjbGwbeknIie(jVEpYZlk8hG)4r8ljZE9()tuk6NLiCJ)F)l)kqKTPP7t(5lV8b)0TzRj6ZLnE0janbDa911R)Yx)PR92S5pcK9xGBf4h(aqIOSuViIYTpliibUav18YcFahfccswcyCcWO4qIKcQB(tThdu1ffJlFJTyuq62)acmfWlSdfIE9(ySBeidVaC8Vh75hIIFPGpGbf9eHRWtLSdfe869Hz7wtuTOnGAh9ReM88w)amryIrRj)rkk(bCk8Ypq4EswskYNkwE41zB2uijuze4tSFuSFQpMyh)NiFYJH2bUHKbZGaWmvmYV3pKsKFl63UdSCS3Ki2)Ja0leHcSSRj2rWAKWzo2hJtsYikmLZUrHPXraVJclODcoa7shJJ2VpkehMod8WJJ2ak2Q7qUP(GrE2EIHIWGL5wrNnzGif8JE(j7bbWbm2oRXGiV8lZ)r)nlZF4BNpQWVR45DqpH8dOMQ)QaPNU8YN9dcCsbVYS4N8FctOujbqbWfyKljnJAsutLOnoG(5aozjOhXHQjv5t4uABKstywkAp2bfN6NKQMy7aVPDGnSKyJUO8oBrXELxna7nI4omRgvNbtedLZDywAAko2XnlorIvrptiJrG)gXQNtGzz7ZVtnYQH95J5jPG7Xpc(xGTDJZdUElVIik53C2JHWRpQ4FS3n9MLj40uygCYmUx3j)Vhj4FOxrARyv6wY7sErnbDWeaqdD2hrUxxnnvuyWTokfU6gOVESmqXO9(EoX4hWH4yKr54BZ59TDrHofXNZDxfPMgFw4Td9xdc9)hUbrlVmi9X7tW50M76uIoIS(WST(3mF23w8Vr)h7qF3mRAOql6cVLZfpmcI76g5h4al8JdtkcqA2jt2BQ0vR6jYxlBuA0dpeacw51tQcctcR44dJsiyT4wi1DW770lw5JDdNGmAmS4amECO827FAVt5YZtug3NKDg8gEsfM6l(aVizPNIxkpvcwG(s6OBvMOSahiMXJIRWmUK1h4NDcV8EizQjfmP8115ehd5dbp0MJU1MrbkhldgwW0rxKpw8UX5q3cCQZ1AbNuSST5ArgeaXCFZqUfdQmQv(CojOn42ewmjBhuWJZgCW2SqinJMmk)(J4No4hcjmh6w41cVjKOhAhKwUoV2C28uKV3ZOGhnYNIYjsgLa1IvXiYAkp8Iz(4VtWIvWakPwNfhsC0YNXzMCjzUUzRZsuqZuuajJCAPJ(UoqzQPZWHKbvpP8lBVEHp8uWm3yycu5km5PNzWhleJ9s4FHrxKt4zI0Ag(7y3SunZEjAkkExKGNqjBZtlU650UQlDu6r)qveRus5Px(IyCSHqG88kgR85pivSuSYGlurQt(nGzOqjjKnUyj7jC24Jd8eZiLPaqIB4VNMHcQTCuEulLbJ82HsGjYjoUBjpyDYRDfS1rb0QMk0DURol1Fh2jb8mX3k7UXONGzNKhQk0jRSA5MMO44S90Knj5vKx59SQRsk)XgsLBdx2qdeTGmIHdFawX1R2sUKnrXfxJLMc8NZx2ILKLvTKXS1JkwEB0fRJssgDr(W6m)eh6)Mjjf5WdrNV5AUm7Zx1bwGPY3MjjvZ(AqMIf84Ls)WmSt1RAPQwUmxoblwP76fFymb6uZ1brrEW6ZXVio1uizIyKRpkaI1KK68SFi4nnAm)K1YChpm2c7Y4lQK1O4uhYECvLlxagMLnPs)lS9G(pPi5UkjxvWsMsIbz6r0hnfmxQZJrZOn9AoqHusxQJPX09pPChNWb0DakXshwjI9iwLBOKe)hGOt57qZYFOK2)WOYOAY4CDLW(4nmIb35XaW2hc)VJHAWtFrvH)U9wvEgJE8yPgL0wufkVtxfFASgGoB8JXwk5cZUqrynL5Wyvcgft3MiuJuCuZk2CuygeK(rzPo1ZEmVJcLPpwyGQFZy8oGPj3C9SfSWS8IdxG2XfAYbzpgjaYY5t6GDU9RTxOLqvaXrpbUc85QulxzsVncqL5BuO)fp9tzbKDWATFazp8P(ixij3hnQp3t1xTNKuVLkVGpwvy0Qi3ClPE7YRpuyWkKyyy3ztaKQ6mq6EC5IUi21ZVZcXw2KAXScl9glZrL7wetCvfjvxx9auJxUBJpOD7HIVFPyx)TixER0CwbiRrH0GvOhIcFPOeKcZs9Brldr89GQO3j)1O3rXBTf9uKR8xl)w5VNGRgPKRsdcvS0RisVfulP3lfR3xZ4AmNMA05tVXV9UQ(72frAvCpmnfYtjLeMpYUrTzJSRQEUyTxSBZeBP6jBGpGSEWnxn)GK4i0bePzNkyvQTyXPr55I36(cKjDH4LarH2H(Ut9RDTLMizEaS58PXqHJeb6jmzF525JbcxfjGMm)OI77fLYzkxELKi71SzDm8TLgi7uEj6UMX(bwt6GhWAmeJm(rGSF0QQRsYngI)JFzRfd58jhsJSm0lSjX9TCZwK4f)zDjpz9pH1BbDr3kVNfnl6cn21QoX8L5SoXulDjstB2efNVfCJUauHNiU1ZUAwPSxryWNnnI0uDqC24heGJzKQwdGmVjE0M7ny2e2nODZK1)olmv87HNeZht7koOzfwjQHmi62YSoQ0jiukK3Xy1gSd03DVlH(3SyXHlgBrXIt6LRx9MsE185TCgCUGd)N0KQXIkhRfZ11IpU6iJIST(zzCESepJX2z9AAZLeOSkmC)8evfDL9gptkULCAvO3CI2ugA)gpiZWDXyEEtx()ZPPCYrBhq6LNR2I3ZsJCqPPi3h7sP7wT5MPrHpKHRT3M8jGOWGWYRemBKeJQ2EQMe2yotSxa)9TOSKMPaBJWW)Sp6tZHTP0ur8gTqvqERTmVuTPlZkTrnK2ZpZ8Q5MVzdReNyYnlSAV3M3(swSH7QkkrIuzrTi6QLrR1ZF)2iXCnAHcWrbLAqNsCUfYGyAV2LbTD502LD93gHVmtl270Z2aykitpMv2uuTm2TWYcs5LuIrjrTZmWMi3SeBd73XZoq9mW)eEIbKOGFEoNaSqkF(oDaFE2CfgTLEMaetnJ)KaKhcOpBn6j5ebiOeX8NdGJOsepWNhabfHDkaoIkXqDAakf(J2zaqAoaTZWWMr2ZL(p1NaazPu0U1NTOs63P9)xFHhTXR6e01Fj1P0op0pg98NTzbN70)BtN(Lxnx)D1(yy6T19K1(7(ByE)0L)EQCYg0)O0JFjrxTPZ(TZa9XTd)9EXhjA(7O(7ZI595RR(FEk3Sy4vtV8hILUK4O(PVt(L2TFV3)(6BP25U2pWDTxWn7TOx9k3q7wYVpPTvw)gd0DZ15(Y3XDMOxEPskREO6bV427EA78Ua))i2VDdZXSr4L2DmB3IlByG4KlUzss7TUKIfAjpFl6OoZsDI7JU8Kw7gNpvDpx6(L3sr(42Z8byMLvDkxzGAR7p(GdFCt7bOXnDWGkUPVbaex(49jgw4M(Ecm40kmhpiGB67pGFZKi1ba3YEoFAb5TPhBODB6req3M(bcg3ujRDWx6ujmdnQCzjKTvTY7ZhnGAJWJJc8Sn99lOS92mOlU8YWbaBtpoWU20LhrWwRI4hdiwRI69ay1QiYXdo14e0JfiQn9na60MoaaM203vWK2uvGJgT6fB2hiDqIMSSUnV0DTxPCn76HW1NSU(uYj6KFkExIATteOZkh1aN04mz5Yl8QJeUIdpf4P8o0)kk2HeOszoYALm5JGjGXeQwzxwqQFzj(5M0GOh8Dns1TqC(YJth5QvnF(2LFPCbIYk0gnwYJq55mi(wIVhM)CmjJD8n1IVXCfuHc8DqDRE(4BL2gSS88F1ZevNIVXJVq6ohKT)GPJI3eZNfprBZKdnnogSoAhIlgC9IsRgARZYLx1fYxZ1rd1VTtu3nkkGm3mjFaOWik21ZrJ11s0XJfDq(dlMCPoFKj3CL((SEHS3oB)KjtoOtqv8whup34z)0T(HlMyA4VXEvztRqKDWkzE5spALvo7sVDPpFPbOzZlMk56Cas5Kj6p2MgSagIgvZC2XyaYeVcNSoQY3k6BAqnRsHVUiXhAP2j5t4K9AhpRY8VEtNvYpvzLpMVHBFz(On(pSn1PWx52VnxhVRwzSKIA85Ty(rzpmQA4B9TPvucK15Igf1YUERoZUQmx2lATSKgzvkzJfFKg3(IdkWnY8(Jss521Fd5ASu(x6rZJrh3Krl(eoG1vhBXJj0Vn(V0dw0z((1v7tOipY(q8XyiLxSV2bd8XIVxcY6tJUqTjjmI(h)We7h3MQ6ZBPlJC1nvKrVMgJAdngmiTza2sr6Z8Oh7B6PlJCvI)PCu7uoT0cvFqh5KNz9sLNorTPaRkB1rnVrEVFH8aRNa1nlmkzt1E8NRLeLyd6bgQUio(g5xwcx)RysTAWoa72OeSZkUwvO6OO3sfqyM8BMdH5ISlo3aLvqzu0NQ6eHpeEiAh6vlqY(4f67ynNLGvq7si5q)ei7jIHdVFlevlgf4Sp6zCS4w7OV6wL3tFzXY8aklG7QfT)ugxu8RAPrDjZsmqtvFOZp5wJF6KAmKKWVWP61p0fTh56Ns)1KuQ1t3h)(j3cEI9NgktOMpOJZMqRmHn3vQ2Qb9u7BKgZYR0USaVGxBdm66GTon66R76iZ4XLvDF93MxCK1l2DLVE9eXTxPT7VYQ7EcC8b5QXV(UK9LnH8J0lZob)J)g93b4InuC1FE1DCZui3S4x80v3PzbpGIX(P4yF0Q70zQ7(eRE5BPzQv3gbxLcwwlnB5lc(gBHmSa4GBGADWhIf9lwArRwy8n2QEY976Kz9R2AwzlwE2SAHzDrdZAPzKBbZA2XwRr91CyZsNef5BkuKY1tSxl6ZkPDCK74UukyEsj)2Fxdo0KTMPHb)soO5Z3HQGjn(qou0Wczl)ukbvOTvlfG3E8)AeVu2a4ZKT(Gm8odmml(uymAvKBPli29pT7U)TD3MpU7gqKMSyQ2Nt17DL1eWPPlqS09pVLo0sK)EVd(1ugXiu)7Muh(TO)yQoTOrbguPFYKkv2WGJP6yr7kmOg)rfQbpaR1snqhqRry5vZvTIj3PqOL8KnDUNF6yDbZ16aORrnddFIdD8ycvyjKEkGOUpmlHSdYJedrJJnJb7GQ0xQoKhT0m0fmzZ0b8qNc0mzewOawNmAPcilgq5e8HgF2Anw5qvzBthPg8InawbHAo4rzLUcZkDfNv0b0k9f426cYTrhzuvlAnc97PrcnEXQYYQSRFdGzQqWgqiDRLaBgvrvL)vhvuzUdm4D7uHVBDXoOmPn(i18huaAWmb4EJuYD7SyYCnEhG3BQd(tnxQsoSZlSjXkOXNyO1jnEgx3mN02TZOV3l5SbMWr1yB71Zh7cSlCgeoSRutGQmp7ZALsCX7kQX9Xyv0RvL(RSnnUKm9dkMSaQ04SXVnyjh100mn5stt1hv8WBCy34da8Y1e(U6jaZrT5ntaU2henz3hMBNlQfZXTh15OsMQ0nPigZaic9bh1egjKeE9WBguQrnFQsIT77xImJ4WcpDVVnRt67E3CTQeQhixAkpAMfQY9AOcq7AhNPnus1MswTF35a3MmsBdgsvMtRDOBhvKuTbHS3Ocl66QuX)SdeG3DqNErNj)f974NYzY2Oqs7DkLPQstr)2mAdpfNtZn)Ldx8OIHQuc0xtLnIHQQMKiE2uSKUQTOAIYt9qfO31tvXg4ZJkkQwz1yI8TqyeZc3Um6TmdBQEOCjodDgXg14yGYEuHw9Aa9E2SgG3JYAvBqHYLFmHfFRONYdyLvugi1soDhcWCdDPdgJRHjoARzUjm4qxQtH60ae)KPysbZpQnshnJQdUFMjCtq(JWbvr0QbpFMjDVb)pISO5KyvbriQLf9SSnGciryAgvsvIlCGqdVOzg5u6pCbseZMbDAuWeX9UsO6fW4zNjivS566EnFgU(1EJNFFbzqIW2miud73xpv2podrQKUS3qS(2CPjjBjIdQwseFbQ0Omx2k0auH8yfick)dMNY5MbvBAhwm4cdLTQI7kd02ANJ7PbQdPkrZq7sCTTvVowOGivonSNp8JXMKZHtYyaKOCesKk4Q3siAUtWl6Pv46k0jszUYSnlbdr1luwHPIwdQIuw2mWUUbkP7r6ao8WOGo8wKk1gIW)24ErtyuvqEU0txSW60t1GsJuUPkiU2TrTBW3iLFk3NGg45Ok(2ACDKYvLBuqtGE0s2AgWhPSvvA0viaPb(LxzPisqsPUYeJRdnKgyr7XVrkZvgLRgMrEC4TYJEQaaqAR3B3avsQWOQuzoaB0KuuvjohapsjUQIHRqpst0MDY07nmuQahkPfKQCNwBaBCI5ykr6zBQ7bjatz(N5Odb(5wDx(hSrQM9vvzrIMZjlz4XWsQOA7xwidKlLzKQ9j(iSpOQijp6vQLQJeUsnKVKYuBpVGcqJPz9PzKnDpVgFnopfd4SdLRQcPvIBD8Yb5Ehb00KkhndVvX1cc0DG0SsP4FbyIebnniBwvQKn)RI)AWyZdMo71DeKnTbZy4MUxBtvRPvndLQASugoB2oNSc3lgSLqy)xBgHuPRu3zVCaZHY9MHh5hslgvK8H5z6Zbu0DS3W2PoC7S1FaIeCHQJi3PLM8QV0EIvUL9aZM2n3jia9GU7F6XauQTrvg4wgCT2iMcw0CbjolTmrU0nUJ2b7aPtBcn9vvjYxv4PCLrerrp1qkkv8B1xy8GI1Ou23XZqsDFh9n8QzNKThcqL1)y7qNutF9kuXwv9bYm92l0wwl)cvz9RBVdSzyDKU5RMq00v1)OUxDUHFNB435g(DQAy15g(zKB2Aisp3WVZn8JkZ9QFcNB4xFKSZn87Cd)oIUx0egp3WVZn87Cd)o3WV0Zn8Zud)AIvBPsA9NM0R92HsaMN44ULqB6R3YnTTWAvBxbj7PwcmbaFRS7wTNHIB5bvcAhwJih71Lr5uZT9sdw3PcwQe(u6zBLjNqAb2tnu)2VCs)vM4DYVFiR0Sptsf(EpU9M9l)YW9t)Y7OXoLZ4Bs3EpU9M87(YjEkPfk)WmULQUfVscKwn6OVpQNGFQpQ8WA81tX3gQMbu4K)JZV3hYxPRwt7nlsD938JkMxbyoCSovz70pPJ0eIv7x5NonsknHcRIRmeJ895GDOjwjhoh1ovPJEmwRg5EpkXsyD5)YSaDc2GLN6AHT4kDogFGbs3r8s5zuf(mQc)jf0Jye3aQc3kpwjcyVtaSM0QkcL0xT(IyQpfKdTI1IeoBNYvVcmELt9rSCOvolYbUDkvvPj8k07bmhUvuNnTUNFY8Nk0fUAXDLNJmH(Z2kdshpmI6oQHuhlTNwWEbwnMZ35Zhoe3kHvwGcX80FRWCyJv)DgrIL9EVlrK4F)yYn5mRPSCHdkqVTAnRv90JeX63ffXJNqRuzz(jV7XKytwKHeVILTphwyxL5kXcL8Hb5IBLklrJ14Lm0YVrFfvlbEgdJ)KwoFHRIW5BNAcuVt8wiMs80)edwX2SU7z0mU8wNrZyAi9ZOz8z0mwVlQQWZS34mAgFsmRNrZ4ZOzC1ZEgnJ7ipfNtZn)9mAg3Dv5mAgxAspJMXYwA4iHMXP01s2soO5)34h9d8F9(X)xrKgZeNF8tw9))d]]
)

-- (1.0.0 settings) each priority's stable id: the store keeps its setting values under it, so a renamed pack keeps
-- them. Hand-written, never changed.
spec:RegisterPackIDs({
    ["Affliction (wowsims.com)"] = "warlock-affliction-wowsims",
    ["Demonology (wowsims.com)"] = "warlock-demonology-wowsims",
    ["Destruction (wowsims.com)"] = "warlock-destruction-wowsims",
    ["SM Ruin (wowsims.com)"] = "warlock-sm-ruin-wowsims",
    ["Shadow Brand (wowsims.com)"] = "warlock-shadow-brand-wowsims",
})

-- Soul Harvest: its buff after our kill of a target that yields XP (the "kill" reaction: the client's grey line) while
-- our Drain Soul is on it, as wowsims (e5a9cd2a2d talents_affliction.go: Drain Soul's kill flag; the talent row states
-- no proc of its own; Fable decision 2, FABLE-FOR-OWNER, until an in-game check). To grant it at any XP kill (the
-- tooltip's reading), drop the `victim_channel` test: one line. shortcut: a Drain Soul stop read an instant before the
-- kill is lost (the belief keeps only a stop at the kill's own instant): the dim side. Under the Map restriction no
-- kill is seen (the GUIDs are secret): nothing opens.
spec:RegisterReaction("soul_harvest", {
    who = "target",
    outcome = "kill",
    now = function()
        if talent.soul_harvest.rank > 0 and victim_channel == "drain_soul" then
            applyBuff("soul_harvest")
        end
    end,
})
