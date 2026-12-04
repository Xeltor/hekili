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
    20261204000,
    [[Hekili:S3ZAVTUnw(BXFX1UUxh7CJZ2wehGU7(Lz3oDgmPa9BwrwsowtKLm0JKBwyKF77HusuuIp1lBNC9amZKRL45fp88G8iEwnF1FU6bBZyNv)X1ZU(25xp7MzZMT6H4327S6H9MwpB(e8h(M7G)3FBZgpxRy3a)3FC0RbVg5UlAQvWUXO38nVatBe0wN46f)38xTMlGJ27yT6H)63(x)()4)6)9xnjqC1dBDTTDshMtKLeS9RV)y8wN3Fm73UAtqOZloHV)OTZgZeV43F83(N)(7pc)m8x0ajX9ke6JU6vZqVaRNVYEF0viY1o6kGsmEne43P4Fy6)okWF8pbyk00pYd4dB4Vdqy2n69hnTTd8)b4pE25TOPV)4)TzS5VYHIg93)B)jaKTXX7J(1RU6j34TjRrmXvvE1Xambc38M1R)6n)812B28lay)D4rEU(pbGiij2oaXr7t88IGFW0hOi7e)NCc8bcjjcKiEoMH(ikfyZ03AVdavlZqN8rS1X0lE7xmbramGDM(MV)yOJvaqdVby8FeA76Bg(wgEaPO5liScVv0otpV3F0pz3AeRfSby7G)eHKx3665GiMqZ1O)i2m8jNyyWpHWEusuSPlMSSDwNSztgLGPrapHUbHUXUoi54)Y0f9AM7aTo0mONhiMYMU376JbYFf8xpasoYirK9)0Z8nerbs21i5iinIOeh7dDIIsqmmgZwb(XHbaUrAfyyh545yHNJd2VpW3XpEkOthgSbySvpyIvGIMUhjOqiyzQu0ytcqsE)KTB0EGamaHTXAhGKx(1z)K7MLPV89ZgMPVL9(gMVy66Hfv)pmGEYYRE11ZZioWaO4xCFXbbPCay6b)abCrXjyrIyOeSXa4pdqjlY8zhFXGk)nmYLnCHjSU0CVJHzySBuSyGTd0M2bYWCGnCq(t2AgAN)REo2drQdtlb1P2bV6Zh7rBnJJDcnSscJ4ivKJe0CeOVHK6PayAY(0NucSsqF6CEumOE8tG(fiB3y8KL9Y5isj9HtF2hg(WS)XER47wg5ehdRGJMsnCJ0)EiJ(HCgPUKvUAjTk5GseANraahASpa9SMkAkGqNlDesCLfq30xcOqZ9U2gHop547eAQKoUDgTUTLPVrM95u1vwOjrNfgTV7AGO))CQa08FgO(W9roPWM63XaDiY)W0TU3nB6Tl(r8)yN53uJQkm0IMGB(yX2XeS7Af46zaE7D8JYmqQwjJ3ifQQv8gP(Yggh80tEaHL)7rfgHrMvmCHzjtWxCnO6gO9D8jR05UUJqgocCoaZhhYF8(x2BK7EESq7(GcHbmcBUetzNpWarUEYguAOeed95WrMxMGepdWMXZSEygLJ6d0RoHbVhcMACgsYhUmL4qiEi4L207sBceWym3yygshoiDU4Sr5qMdoXXATGIkww3yTqtcazUVQj3Sjvc0YFpJiZno1XSyuYUDGpTnoEBt8HWmQIO0NpKE5GRpeWSVvMwlmsiqpZDqy5Y0AtrZlbU2VA69Ss8KLor0WOaVGceH8P80BQXJ7ogjwgcWGADsOpsrlDfNAWfLyzLSojsamJn9qrKB7a)dxldiR04Po(OjvBU4lzVCI3)yGmRqybuUhM0WZuOJ574yhrpGHdsb8uwyn15BowjXsw9I4uZWDbmAc5OnnS4I3tQxx8S0ZU(IawoLsdVuNyuObbG04kgj89pWLSe4zWcYi1i9bWkuiLe0(uSK8ggBCD8SzJiLWaqGBoFloX0RK7OuRwcngzVZmcwihzyTf9ILbVupyRd8kL1urMXSJkL2xkyKfuor7XX)jWtNDjxDOnVWcNPJk)dP7JGHDayvnXMp7Nsse)xipDAstexezECgoyDqu0WbPs6PUrg4)nHiZcRgmyE31ubBN6iaS5xOUrOKIfevatMpiAQ01pXXOyOAYQ5EEsbyMZNRx8HreiJnHaXdt2JEQMStvfhqtlAlZVwa2mAi6(5dt3eOPfpl1KaXwxXVxWpJYKAhyFjly14YzJ1pKcEmT1BwE5HRejYirxkequfeGeSEJIxUt9qpFKER9ccSHOScFJ1altiHHMwUMEgiSz8QRpqYdhrBYnpdGdJ0qSpAqH6DqySbANklIi3ZX8fiyCY7KTCfwYmole9ckxKlpct6a00ZMF0yWuQovXGaB8VzaPdZnGLIffODblFFdD8W7JxKMRh4q2dj5FBgf5(e4RlDF2w(d5W(hiQ08WCzMG1nvduCj4bEYZEW0Ip8F7doKg(SCj9t7tU8vhZN7lomh2SCx(t6bod7VdqXg3qhnzkMLRMboehXIjozurAewOCbAknuSUTWubLB)7xE9HSCrYIMZ0hSA5br4ofKrpVCrtSAxBh980hy9bf6SdMvIUBjFpmNa3tM72d5S)w2HfOrkaAX5K8wwB6J1ZnFkW)TSmxYelLFeo7f2XbjFVJ)WWprWO2A(sGf)HL(O0XXOQHYulxGGjl5mc3hbPGA)wMdMscxLorlbNp9c)o1wxK7(TbzBvyZfCzulfW6bZYU72fGoN82tN5qIXQc5bLSPq(v20F4Wyvn2ucMnZutn5CEA2EOd6)U5ZoWXqjwJJB8EmcSsPcWrU0dmVKKO2z(nJY)21AkI4PCmO6KAA2weBDXHqs9i6esRYX3zNRdGVclG4OM5N21Y(kNunLB6jtKjsyvj6yoPbkgRDaFdHpdG9Jw6tfuUsxBF8ZpmBkNAFgtn401o05z1RYrb6LvTtPWLVfVVdJbG3ruro(goIvgDpnopoYMsYrKxCyxFDg5WUkfAj6CX2eeMULQdhaSWlOLctNpnN2lamONhhGQBbGC24655esavPZyt9MYwnOO2jtipaFGXKJivdrf9EYYr8XODNkLWcsVG7ZJTPGNaZVq0nJelWoGh7Ele8VBXIddgLbJ06xmnEHMyYMOPv(yENpBwnxKNsNW)xCuHOVqpAXmzhAkvk2bb6EQh8W8Or8m6WvAvvKYX2zHL52POjYGlXfnfDrGYROC)r1aeEaJhFOQfM0GH4acPbHGFVwiHhmIMaXHsCrMxAXNgzGKoWMhOv9pIWltL90ujnv1Mj0wz3t6UILehyyghJw23G9etRnCooW)PeNs73mDeUceiKexaXgkY7K9SNlqkGvguozaoFBRzse61QlXq)Up7ItsQk1ua8kL0ad9wkCrUCJuJ0cwFRdBWTwauJRQ7QToOIDjp167In1Ew9ZjwhSlkRxouLgj7klz5gSBD1Gby2IooCqJYmRg0aB6t6LjME5gPw7RrA6vpmhnThYyQLlU4cmmikvFoBcSs0V4b4U2u1QlzNrv5SJ(ewDoCyWpp1KdhBGP6t6UNPvvrQrXOCI2Zqn2c5JMiartFKQhhIb)pFvHZNN9wLaBU1EdBGZ0vCt908RvvBCKQ8gg(JUIx6t(l84v3nm8iPAB6r(7iu1n581POwBKNlsDWmD0Qfc4oTcBATB7pg1xdz)dUuvnNMQQHFcETxv7JHOVdSKrNBE7fB9qf1KtOKQjPZOYZ76PPL8npD6pkvtJgjaXRgAQNa6txT00AxUYeiSQdDmFOTsXNW6N5ZtMDztVsQAMUWHnpBBxQzgXlz(EVszkVbPxQpM2vFmmAvNIQIr4bvut8D5W8dkD4t5Y1lvat)iPRvztuVkGrXPfEzc84pb2K6EPJSSXzpQ6QACHDd6pUv2cd()iwplkwTQdXZ9KY1D)I1bbSlBPwJYT2v4KdAnX5POIv4TxynJSRxDQWpxOMH5Jv1P0b6TAvtkcndQDLO05xgPtAXvq6Ko7IhDYj46gDYP4sgDY50vlQuIP)UqrNC(DnIQIKAW13O(y(4ELHoPVVOqN0JxpOt(aDPGkIwBGU0XIy6674rnVaqNCeU2pN0xx2NtoFVIppnt6SUx6URZZj9ZL45K(8Q7CsVEHDoPlUMoNCeUCoN0)xjNtobxeNt6GRFZjNvx6MteDvBIZErNDzr2fSjVOUv76U0qYMrObPSZpLyLk)c4K9ulanstqrZng36pOGlcyUXo7I0aSmtNG2BycVG8zPiMFXGgc0qEN5)oi0azbtyWZsPm(tTrG4asJzxIxSBEM1PYAVGNCTucv6Jge9YJsHX0y3DoOulTDDUN7PiMKgIAE9fKv)b3pFmRirBUiJ(rBHjH6ld)LZBc4ljDKa97vaD2pJe8zepI7wFDyuMbrW8EieLVTb9(VwYWiQ3Y4LgXpKj6Ob5BFt67)sIhkHG1UEOUOcayzpoV4HY3h8Q757eo)oqYa(nqt5JhpwXeiRmy(3DYa(AzwbbEidYy)JJQQ3EiNAypM(HJKDg(J4SK8llgFLSvLJVBU8cdyaVrNSh4Cz0PObjxAvejlwWmGJ0pJtB4819ScioKur8XLpBCrKJOqxhrFAsFD2WnUpTn2itN7(BNjd1fEjYHinwYoLtuqSOTh2aHSrB8G4jhD7xU9hT2AIdUodvxLr4fhl3KztNnF89lVM6ubQusDKjEQhGMbp0s8WRMvQQJL(maBntZSPKybYk(uwsrv(cw6NKvPVcgcq61zDnpwHuDNZxW3qJsx2c2RBjVB(PTuuodL3YBwfvENXsLniG871Qu9fTQsFsRMPhYlRtDwyouIHQSQE5oE2RcIIPoFcfHNTK)xvKKVVon(CHgny0inEnMtgK(RkcwWruS5)n5KQH3fFDpCXf5BKrbE04RSb7wt7PKjI(uOAYKszPaAIPkFwsQRGxRZCNMK0h0jgY3VvtMukOSJ5eYXCXKgSUUtk8tDAPIVWiPb0kYdV0WcgjXn7Gch5L90ICLlZ)mBCJ3jnQ6XCOr9I4PCud3TqPeEIKAsUzsxrexJOn9(yWhXnAtoI975uNf5BWqwnDrLL(YVo(qgmcsIJCTDwWXos71z1BQLd3m)A1KJ0jyHZvnhz8)om0Fg6x0clc((TksNNQIuKQjuQ0vYvfuSPadfhQ)GuXzXpxYEdvf1DO8VLLObWV0AyKm9xk6BKqrg9InjjDGYYN4NR)xcGY89fVlbvZd6EipOrIZ6KBsNn4lEapkY2eqPIukFRYkzJjtPmdaXhmtgC(yql)jFMNjydj)bIb6HcpzLFAwwPsXOuapsaGZxA9fHigRDn(ULJ4Yr5JFY8P40zhZQCtrJdhjMelVpk3jIGZE(ePudMokVVmKDNJ8bcv4FPXc1sO4lTKKVtefYJBgD9pk81pF4izujxU6RFi4kjuz()HZ(xO5zxv4CzI87nMJVlM5lU4J5IpgXlZU4JHZgkFg7NHdvQYxdVHC(WzQOuv(CoZ5ofuAh77XJ(mVAQVgzUtU(6g7yyu(oWp)NNL9XzsoqUXSNixDpsUvp8ItyeqxR(JRND9TZVE2nZMnB1dOZ6nA1FU6bICc(h)XC0VKDw2R(px9aLNA0dFiLfHxbhRam4q3yNqx4VKkwBUp82KNOeN4nDYIXlUu34nXpEx6iVfEYBHR8g6lVvoZLB86i6o)SXFEhL0OkbB36wqwAJDyEJhxMsvMJDyQJhzgRpsECvm4OstVqfroCQ9ePkDYlUIU4k6IRO2NBPkHB3AGtv2LDC6LhxMtfTQ010zpd2x5yICr91kUOYDj5LL4v34qsvkNn13rVMZjiEIx9qLoFaVKlZLzu1CgTylhdsUDosD1uPqTfvLFKAML52fHxmh5exXfRFnPTt)v9)qAQSspoGNomVwBaiyw8PqyGy4BemhxeuunzRQQu146)NnEmB8Qw2a44Cxpw7l7re3VOc3FS40SavpYn6G6lI4RoqxrqityGG82wLEsZVYjB(DozDU0jR0Leqm8)HMmm7UcEUZSQ6DciU)Nfz1afncYZkDbswZLv8UQCBBjAwIz0(UTeXP)IkoLU8m7toTgfjAZ525ZuXU5fsAFYQAugRTGfffYfDxwOMCxd72cyYruqwfFAhTLykwIl8R6q1N1Hm5POW(BCee80vy97LhZF7Agd13LiILRg0KiJ)LssRdKcnyJDqluAW(Wjyy03FxYUgHBBxAOjTPb8mt1a6iXDqdOVNMjAMnYQHZrmkvStLDGqKZ(I2c76vJilNMZBiaDhbFCALd1SHgGLbIIlRHYaEk(K26WXQVo0e5GWO2KLgZdmT5b0wGupjgpTMbvNTpB6ZdI9(H3(hHbd2up7YeoSQkDnpjrH5ADlYJI7ZKpsP0vPxqG5yDpqXp2jWMPmW8n(IfbIICTnblWZKzUMz(ZAD7I4dFagxlABh5Dwb5GPDxD3A0JeOe)NMMibw0ike2IlZUUx4qEWhG(kr1R7961zjWI4QH3w6E3dTliZ0tJud7a63UjWuMOGyXxmXDajuNRvFgbnhtUhoVUz9RXvRpwClkEz8l2bI721xd(CpbOxVnOoDNc8uQOq)B(jQEzITpNyREBqjF69RIYjPJmqIXHUjdq1JlQhMXyr0g)wCcgP9YbEGwNl((8SO0RHxGjjHBLB(ikApfnLQOF3oQhyCqgFHTZ)vrHBQWOGome36TaJurbYjFN91bNSMlOmnq1QmWKHO9YtEw86qgIYtNd5Pt65YYVhZjcdos(UswdwrNoQbMuef4GYuhRbXWMDNEzkQzMBy(OHEl1HlK04nqO(MABjxvV4yfUiRa)FMjavZP4QyUMRX(tiiU0DIT0n8O61GnoWdrHswUjEWJX42mpWtpYGzq5M7HAaxTjFGNfeGHsTNd1GU1n)deTiXEzXDmSyArokRttbbrm6wqluxc10KM6Bo523UqqKzvtIvYKfPExquTQXyONiiMT2qKnmxsF9O(cp322KrqeBv7FvKF3CSKFucIyoLHrfY62zCJ3uZooIykHDayQruftq1nqeqpA1er4FjpIXCvJQvLdl6CIbJwr2D510gQNI7XPvNGzIQM25OARlF1xDbfmDw1SVK5yv0z3rzSBAFPoKcMWfEi5PXobd0wkX10wNcg5cJfoVzOi2rzrpvr7MQcgLvnSlBII7Ev3HtpeiiRFRGPAfw4pnQx4agfzKNk80fl0o8ujDPfm2ezex6(B3S23cgFcRRTk9Zfr4T291fmwfz5MPrVOjAv3WxWOv4(lq6amkWxAsASDcgm0fgyC5wdJcuu)(3cg5cTYvQNX0p4wKro2gaJUAVnRPYGjgrP8t1WwurfPzIuPbVGbUO8Wl6EmQGn5R)O1THgb9HgCcPcljKkTmb2ym5q9K9h9aNgtt61XHbQ1lS6H0VxQyo7nRYKevhtweNEydgx6wIe8lkeIL)68j0v1(Lius6)nsXigK6wSQ0n2g58bZVuQP4GrAvtwIqktxZrn)u1GKS3xI(jL2LIBMAmwfzkIUukOPL(Or7GjKQMHkqzziWRv6up5rMKGC)VIrFvdvIqpVETJMON)Tsmc7m7ziL8M7(WFO)6qnh)wudtggP7ol(E4fT)JibuvZJxeqebe(7u7MQ20Peqvx)i9tjw1hWm7Y)w3uFK1vFQBBkjHBB9rZfOfxpwijQ6nlPKuEaNz2CPwdvg6NgeeM5QtDQ1TDoim6R6gLU5bH(i6BwlZruHBFqy7dQPnNhPfXyZAGqs6GqnLklqx17v8oQhcv3vNKVRarnrOcfrHvQuPOgUrXEvj6C(kdeXfNgVd0w)w(dVJXwVUrKQVBnmzlkXnERH1NO1CFqUruMDY23fDSpmuMLuvDWOvLVpkwD5WsVCyPxoS0J1H9D5WsvInDfeXxoS0lhwkMMB1zXC5WsBdLD5WsVCyP9O6foGXlhw6Ldl9YHLE5WsJVCyPQoS0QxZKX14tAbMrT3zgbipYWAlc24Hl)sksRTpkw95Sj5(Wu0flgZD4a50qOihnU9W6QMQ8rTrW2)DV3vs2RgU0vRNsozTu5URNkFCMwu(TArDtT1UPKtsdv(iVqsdMx5usS4toVgTrgH3zykUw3RBhSL3sBkKvZwuBb9x5lGI(0PRQYYbDLo4j(9PwkvDQVGTsNcUA8CQAuT1Ot1kPv1s5aM(tFJsgelSmk6hvrDoGo5hRxZ7a4hZwaED6b4kwH1mzO(T57gTKK3sl9CFO)sy23JQrhuThEGAg4SDd8unCH3I6YcFMKDtxFHPZpOy6Ip5Y9P(3F3N61IfQQDvJBuColQWwoZJIQJVZ0u6dw02WuFdl9RClZCZz)nXES(NY6L7y9ZEMTj3X61AfbhcS1PLvIA1)6Et1E4qB1qC1f318CnYqSZ47YBucnFZCg29hJRrcTDgdxSfeLy2l3a7w1Us2K4xG5e4RfXYt5H132P62wxzCgFcUl2))BNZOuyyqGGONL(xpjLEkcfcfI0cc18Dp7fTfdXDnb7UIPPZnWmoUmRz9vzaDsCJ9nIf7)psUGANl0RozgkelOC3XLWA)5Uqk6qyO1QFBsJ9OGmHE9zQHO0DCNn28CzFnfrtMT)L9rY5YoK6o(vP3ErkXscb18O96FvluU0aGJ770MK)yvyFKwK5ysQthaBV8WjGO7rZci6UfeDheDpxj7QXD6GCdIU3UnGYa)ni6(oDJ1L889br3J)4dq09qAEq09CIitqlhi6UGpfq0D9oy0gIUpgklp4FWiNVEZC388YXtwpmIE8EoW6En]]
)
spec:RegisterPack(
    "Demonology (wowsims.com)",
    20261204000,
    [[Hekili:S31wZTkss6Fl(f1sR6rw2hRZ2thh5iMD3xMD7DMjg3r0VjmcqwmgbkaK9XB4W)23SkGIcQSUWfjl7dpmt7dxYBvwzLzwfFA1vR(9v35AN6T6VD98R)6vxp)M5ZNV6U0x27T6U92opA)a8hH27G)))lVDrHrbrp8YB3p(5ONt83LmZjA3eYt(sqKTlHARp4hK(xdxTgLWj79CwD3F8x(N)2F))8)5xDzuC1DB9DD9YEnVehfC7xF7(0TEVDF(1UCtuS3tEXVDVR3g7dbPVD)F5F8BVDpC53UVcro4FjH9jx(SDCqKZJx6Up5sI46MCjrsS24h7zTo2o0Dg9YZ(xjrHt(zGFW1scaTXf(7ic)9tE7EBx3OWFc(Jh9EjzgWm7u7FfrUg))(x)DGiBtt3N8RxE5d(PBpSMOkxw7rNa0eeF7BwV(l38lx7UzZFgi7Vb3kWp8bGerhsDJi61(dbbjWfarf07dHp4ffccYHeWUe4zhhsKuqzZEQ9EavDSJ9kEJTE2bPB)t2GHaEHD2H2VDFSNteidVaC8Vh76hAh)soFaBP9teUcpvYo7GG3Up8WU1evlAdO2r)oHjpV1pWJimX2Rj)rQD8dEPWl)aH7jhssT9PILR36dB2Kljuze4tSFuSFQVhXo(pT9jpM9oW3JmogeaMP8b99(HuI8hr)XDGLJ9MeX(Fey)crOal7AIDeSgjCMJ9XEjjhikmLZorHPXraVJcZPDIxGNdDmoA)(OqVW0zGNDC0gqXwDNTtQpyKNTNyOimyzMv0AZbqKc(zx)K9GaybgBR1EGiV8lZ)z)nlZE4BNpk3Rl)5TSFY2pGAQ(Vfi90Lx(SFqGvAKfiXp5)KhHsfeWoaUaJCjPhOMe5ujAJfOFwGtwI9JEHYjvXtyvyBqPjm70EVNLDCQFsQCITd8M2b2WcIn6II7S1o2T4QbEUJiUdZQq1zUrphIZ9KT2PPEXwohItqSkQzczmc83iw9mcm7W(S7uHSkyF2yEsk4E8ZG)fyB3y9GJ7YRiIs2nN9yi86JY)h7Ds)2YeV0uygCYmUx3k7Vhj4FOwrAQyv4wY7sErfbT3eaqdT2hrUxBnnLuO3TosfUQgOBowgOy79(UwXEp4f6fBRvo(6CEFBh7qR84ZzURIutHpl82H(RbH()ZRgrlUmi9X7t8YOn31PeDez9HzB9)28zFDX)g9FSZ(76zvnfArB4noxC9SH4Uor(bwWA(EHj5bi17KH9MsD1kFIS1YgLg9WdbGGvC9KYGWKWkw(WOKnSwCdK6w49D6fRSXU(tqgngwCagpET427FAVvXYZtKg3hCiSG3WfvyQU4d8IKLEYFPSujyb6lOJQvzIoeybXmEuCfMXfS(v(zNWlVhsMAsotkEDvoXXq(qWdT5OBTzuGYXIGH5mD0fzJfNnohQwGtEUwl4KILnnxlYGaiM7RhYnFqLrTINZkXEJxtclMCyhuhI1gVGThcH0mQZOS7pIF6GFiKWCOtUxl8MqIE27G0Yv51MXMNI8DF2o4rT8jVCIKrjqjsLmISMYdVONp(7eSy5mGsQ1hIdjoAzZ40tUKdoohwFircntTdizKtlz03XcQnnDMxizq1fLFh2Rw4dpfmZjgMavSctw6zA8Xc98Ct4FHrxKr4zI0AM339CoKQy2lrtTJ3fj4juW2S0IlFoLR6shLE0pugXkKuE6LTighBieilVIXsF(xrfljRm4avKALDdygkuscPBflzpbuvVxGRygPmfasCZ77PhSdQSCuwulPbJC3zNatKtSC2sEWQKxXAkKwmq4EUMZU2Su)DEwjGxP3TI3l2(jyEj5rkdAYkOgLz(GBmPHf08jYQ4EwX1if9yczYSClZxXCDuqkUDJrmVWhG1zDRSqlP1jovzPUW9z8LTejXoyiJzRcLVO2OlwhLKm6ISbZz(jw0)ntsYZChIj)TR5YNpBTgyzLspAMKuoNRgzYxMJxk9dp4zv(QgQQflULrW813UEXhgtGk1CDquKlSQC8lItifsHi22X3oaIWKKA9SFi4nnAm)u0ImgFDSb2LXxukRrXPwKoBvMbxGhmdBsP(NB7b9FsEkDLsUSqKmL0dKPhT)OPGzsDwKzgTPxZckFcDboMgt7AsrFM8cO99jXqhweXEeREn7Ke)hGOtz9Lz5pvq7FAuEmnuoxvjmpEdJyWDEmaS9HW)7yOg80xuv4VBNvLN9SF8yPgf0wufkUtBfFASgGoflxAGKlm7YoYtrXnmwL4zhtBoKDTeBKZk2CuygeK0rrbovZzmBFeksAm3av9MXE7aMM8TRNTGfMLxC4c0ooxtEf7XibqwoFslSZvYjXanpxjC83L10jyz9lesxrHuZEMoiY08ki5FBOml4yug7RmCl36G3U86xZhlZZHbgRS2eazvodKUhxUOnITtuC8H9K7AOyJntSyAgJwmxOIek5UfXexw8q51Lp8u7LB34J9U9qDYVK3GEds72inNvRWA7qAeg7hIcFjVAHCZs1BrRyq89GcE3H)A07i5T2A)uKd(RLDRS3tWvJuDuHbHkwQve0BbL95(s(I0vmUAtePcD(0B8BURkFrsT00uV0Q6Zhz3OYSr2vLpxSYl2UzInu9Wg4di7983UA(RiXrOdiOPukyvOzbCAvEU4ToVaP)MlEjquOD2F3Q61U2qteMhaBoFAmuThrGEYJ0cTD(EaHlJeqZaFu(9DJs5mLlVcjYEfBwldFBObYmLhr3vm23ZAsl8aw7bXiJFei7hTsXkLCTH4)4xRz(qoxxMYIS03lSH4(w0HeeV4pRl5HTvhSTbqv0TI7zW(6CHc7A5MM8L5SnnPs6sK9xztuCwFZgDbOcprCRND1SczVKWGpBAez)VbXzJFqGxmJuv2Rg9DEJUpC9MnHDd6gpY2Qndmv8nEdX8X0U8ZewUvIAidIUTiRJsDccLMK2f)KQB23vZN3WPBzdlW)jnP0Wv6fSyUQToJROVOit7(mgNhJmmo(IXfXE4lMoBdluwmFbXQu))KxPkYEhYi13wS4vKWFLbx7M)1yzbnh1Z6e7YptQbMC(tOm7v02zW1J)QuzIYer6qdy4hIVymVSsZQyyqVv6uFnOpb)oQfPJvJUA8Myn4J9XWhtWHHt07I)sNwWrzdYoKgzzNMA78yBApMrD9pnk8HdEvA6pFs(smiSA3aZgP4dWUlSnlzewBDjSxW77BTpKqESMkm8p7J(06eRlnLeV2jkqqERKknQ2OEnk8WhMOgOBgUEEvVb3MWkXadCrbk7V98M3wat4USc)rKkdQ3xv)cuA983VnsmF(gOaCuqQg0QItBGmiwAPzvPAwDJTjBmte(IQzqdw3I9htxqg0DVQjcQ42zPFIzRccu3Yy4sfcRcHYluIrjrLZUZMiNdjMUktlpdpvlQ(t4j3brb)8CEDyrW(8DkD(80VugTrpBoIzcYFICYcb0LD74KCYCeuIy(ZJZrujI75ZLJGIWonohrLOVovofc)r7S4GMYrZmmSzKDmtJt9jXrmdMwS68P8C4OU4KM4kWN(APBDVE6BqQLPzUvFmo7nSgkmCIBEFoXn4v81DxTpgMEtDpzhdLUByoFoTnDu5Wg0)OCwBqIUAYjSPzgOpUN0MoV4dIMFgDoByX8(8D6A(8uJy(WRIZutFS0fIJ6N(tutHD7h9Zrt1(G9J9PNrWN494mZiTLXnKFdBOD70j2L74gARP9iTFGD4Sl0x6uFnu)(D(y0SJwdEwF49S6JtftpTKcsdR6RtaJ4UDCAp3lc8)J4PDrtWateE0nl20MhBcdeNCZntg9KTGugEd557X5zHzPoXNIf8YbBhNpvNDfD5hzIiFCpXkI7YtlfpXT7PxN(A0Ptr6QbgFMu6DatDAhGj1P9g4Oo9DasuZgVpXaH60Zj4pvPWC8a90PNFqDQorQfqmP5C(0cRPtp2Gz60JieMo9deWLktwBHV0Psy6BCO0qqkTCL3NpAqtArke9oGKo98fgsFFg0fxEP)GC0PhhGgL4CC0Gx0sIFmav0sQ3bOeTKihpaeLtqpwWg603bWcDAparOtpRag0PYGduA1lM0SjvGakww36x6UYRKpIWtsIq5N6TlrU4jIsNfMDWll(awY4cV6iHRyXtbEkVZ(FffBrI0injxLsg(qqcynGYn2Dii1VOraz2KGOh8D0s1TqGAE4tT8WFC7YVueHVOeRSE2w7rO8CgeGkX31J)CeIXo(nvMFJXZPcfVwHcpD99UfDBOpKLaRAMi7OVoE8fs65lEVG5o)Qt0FawfTntETUXrJ1r5qC(GRBuA5qBvwU8Q2q(kUokO(TTI6orrbKOjjzda5grXtDWOXQoscJhl6G8Nwm5sv(it(2vQpNdxG92h2pzYKxvjOsERxLp34z)0T(HlMOB4xZCXketZmaSta9yZ8rXog0itpz7rtLt98uHRYbZYtuDCQ1yBktBLQkOZgZgwXUdr0Uvujq4zz2UvpNes5NSmrhZVtAFzXOn(pSn1kpKYTFDUkExUysbfLgEtx8DjnWuXZwStcLNrIQ9XuuCX2)GAv9XUEJot6YSTMlAnmNFSsjmz4PmoJWUz(A(bH5Bipa5GWW17DnRLVe)ZpQ(XeLBbpd(UIGycJn4Xe21l(p)iw0p(DnRY31twKZ(4lecLxSpbhn8XGpIhs8)rxi3Kegr)JFAI5JBtL9nx1MrUQMkYOxDJrLHgngKMmaBOi9zE0J9HM1MrUsX)uoQDkNwAGQ3RJC4zUUu6PVvzkMYYgCu9BKTdSqsrvZL6Bl0kzt5(Ygu4bng7Nwc5fiv(nkuuCKz55PkHl5kGIVpbmvGBJ5vQe8NhGgQgcZKF3Ci0xeB(U3xuHIwrFk(3ctx9quo0lxuW)4l6JXAolbRGXLqYH(jq2tedN3(TquTy7aR9rp7fl26e1vpk9EQl7eZdOOPaxTO5NI(8IlLlnYljfXanv(hvXj3A8lNuJbsc)cNAD)qh792o(P0FGHrTEQqKHtUf8e7p1xMqfFWsdMqJmH1lN)uR(1YJz5vkxDGxYR0UJ2oARsJU(62o0mECrz3x)155FMh59I5gqbfAgtt7gZQ7Ec88b5Q2Ve7KgFMq(bBNzNG)XFJ(dcF(wwT6)y1DCtvi3m)xb7v3PyfpGIX(PEX(2RUtLPU9ZS6KVLI5wTBeCvkyzn0SLTk47SfsZkG9UbQXrFiw0VyOfTCLX3zR6j3VRvM1Bm1SYwTCWSAGzDrnZAHzKFfZkgYgRsD1EyYANen5Rs0KIfumxl6YsPTCO74UwkyEsxDxnu6dBrt2OFzd05nBfCqh((u)dQqYwwGT(tHeuccCnuaE)HLUr8szn84dBbcmy4dmml(uymAuOB0veBp4f0E0lOjWxqnK7dlOQ5jvDURS6WZpvbIr7GEdDOXqxLU2d)kkJyeQ)DDQdFt6pMQtd2QanQ0VOtLk2YGJP6yWgwOrn(ZsudEC)RHAGk8)JWYRM3W8LmGNSPZD8t4Qnqbyl(ySPMbPjouCOtAOnixDAmSa2uCbKk8YY5O8Sz0qPVnqfOUZLHkfOEgeS5VSU(3qfaBIBXSY(g2aBmeorvztZHOcQ31dwbHcf4b)N2I(pTf(FuH)pDfpbBdGcshzKvbzfc9J0iHcVyzPgvS7H9GzkxW6rKgSH4ThvrLL0ulvum3bgQdEQGDW2yhKMPfFKA(94Ngmtafcj1j3mlgMRXzamekp4p1CjlJUwVWgIvqHprFRtk8mUUEIKnRFMN71jwdQcPASP7qZh7QIZDgeoJQutGSmp7YALiU4Tfmd)ySk61Ys)fRtVfKPB4OKbi4hNn(9bIdPMM6PjxyAk)yz7FJd7gN1OEi18upx1kFtUKQ7NBM3KbthnhkePsMSmdPGwspicNeGnRoYMHcTzFAW2m8pOnfGBgDGwwMX9qdKodG2UbpGJiWj2YM1DTSIqA)U8n4X9XXJt09XyevK69iRMSEALj6oIAAXqC4VyZ4mLlYAAD52cLHZGyK2e0iROksZaJrQijRGa2BucDITvQ4F2EcFgFvLErxM7lYYrxtmhtui0JyaLPYY(vDJ9nHNIbv4cGWbJJuXqwhrv3fdtedz9Par8mP9eQ6VbvtKMvAjgn2rvXe0EKkkYYBsBPZnqyeR71SAOnSMwQEiDXyn5)zIACmafsQqlDnavB3xtKyX9)JW3BKUBRDpkIcOJKYA5hnkjl7Pdnjxrpewqkf2haPg5Wxjaut0fgzmUcQoPS7y1bYj6Y4suNAWqjMIHchLu3cv0mQk8uQNW1HPs6OGeoubGj1t6odFLezr6jLKhLCKllQzztG1sIWupWSSeM4GrjErtp2)0DaVKiM1dAxRFle37sHQtq7OzMGuXZ(IQxZNHmLn3453vyYKiS1J7wZ(DZPY(Xzisroem1eRVohn5CdXmt5sI4lqLgPP1xINLsKhJGbtCeTGY56bvRBhw07cdLTYI7Ib7GnZX90awNuLOEODexBt1RJfoEsLtnTmMFmwNC2FsgdIpXX4tQGlVJYmW6uPW1wW)KYCPD5SaopLVqzjQGAmSGszz9a7QgOq3nKEC4HrbvigkvQ1eH)9X9IMWOSG8CPNUyHXPNQaNrPCtwqCL7ct7aGuk)KEgaRHiPY4BJrMukxL2vK6qvQHSvpKLszR0(IWWWun8lRIwrSmLsDPjgxfCt1WIMJaPuMlnkxfup94WBPNmCbim1uV32blQuHrwFf4GCuDsrzha4GOukXLv)Fj(NQJ2SpCKodKQsqsvAbPY6xqDCtumhtePN1m5xrGw1Spdzlc(lU6USVNQufTywArI6ZjlbbfwP8Y0pDxgmTIPLv(e6e6ARmsYJ)QkP6iHRub7wPm10J2Ra4UQxFQhAs1ZRWzHBOwdswr5QSysfypjVCqU3rapyPYr94tLCnNaThkylvk(xaMjqWSgs3MsrA1zj)vGsS47Wv3HjwtWMjU5Rv6gBfTQESqzJLyifBZCYYDVyWdeH9cTevQRu7zpoWur5E94B8dP5JkiF4R6(CBfDh7mWZQc5zB8h4lb51Aj2ZAOjVekliwzzjNAyaKksfESHBQhPVYCtJM)C(GHT1kVmZcLpN9kQ2k9yXXkPQIfanatUFf2ToIqFlv8LLHn6N2EVIjUu2lnhBnBzvvpoPTeq9E5uLiQpkl13HxZXWwS91TwhxyxVzFhxuXww(ZydGMl0gwR7czzfRQ2AtCokdalCEyEvlK8UQkMeSAydXg2qSHne7uTHodBiMwUzQHiDydXg2qmQm3P(TpSHyDrYg2qSHne7i6ErtyCydXg2qSHneBydXsh2qmDBiwDOgmfzRXuKET7o7eG5jwoBj0M(6sJpHDeKZTvCDxK0vUeW537wX7v25rXMDq5TSOuyOzb2pBayunv)EjPaGgLHLAcqjbBRl4erdamT(6NSOt6pokNj)S3Ssr3Lqf(opU9U9dwu)9lw0z0yNu01QoD78427YpxrN4PKgO89Z4wQ89nfjqA5OJ6nN8e8lutPhwTVLj(TDUEafo5V))HQbBfUk7bUEHPl)q1WnLJ7lMJtasLUh1N0rAcXEI)hNQwnsIKmHrrv664ExoNeQIsQezRuQiDWNXyLjZ7rkayRkRxMDOvyDD92nLTFN87s9auypaf2S4hdqH95UY2gOWUrESyq4xxtaSI0klcf6RwDrm5hTW(wXAqcNnt5QwbgVYj)Cl23kNb5a3mLQS0eEf6CaOSBe1ztR74hW(PcsSlxCx65gvyxzBKbjx3o(4JnwF14ts5Zh4z3iHfB2TywPVxaLTU6MgGrB037SegT)XXKRZzwrT0c7PFNTA1Rw(0dF2A69IWjjOrQmMFYzpqARZI0NGSnwdkmWUI5kXcL8HbUTBKkJOXk8s6B5xRVISLahaE7pP1GN7QiCu0PMa5Tp3aXeXt)tmcBBY6UdqWDXTgGGBAi9bi4wVimahUTwTyxURWHlDGEacU)b2dyacUh84msT6rpUbi4UNHG7))rOdY3rpcUXZQwLaL5qmEiSUYhaBPJEeCJCpbj8WyGVXbbSpz0JGBIQt2ezNEb7pg9i4gBUymNIrq27WVJG7saxhwgG29hEKA2zMtM1LGgULpWU)NArqwDyXb4p]]
)
spec:RegisterPack(
    "Destruction (wowsims.com)",
    20261204000,
    [[Hekili:S31wZPoss6Fl8cnS0dg7J5mZ0XbhXS7(YSBpxIXDe9BixgjmASqIqxSpEdc)BFZQKuPsQUljWgo8W0JpiP8wLvwzMvPpT86L)2Y7DrPEl)73m7MVE9nZUD2SzlVp9TDElVFhA1ZONG)ieTf(V)3EjPXzRs9JcF)HrVg9AI)2KPRI2ogFRVfeHCXK7Xm)G0)A4Yhfs5KDERwE)V)x(x)6)4)6)9xCRi5Y734766L)CEjRuXVF59hs349(df)2vRJI9EXl(9hC9wJYcsF)H)Y)8xF)b4NF)H6ujZ)kSeKC1RO4GOvpFL7UKRWsSBYveHjAk5Fn9FNefo(Nb(eJctca9Wf(7imF9tE)bKRBu4pb)XZEVLmfyckf9lcKNr)T)6VbeztA6UKF5QREYpDt2Jyv4Qg36yGMGyJU9Xh)YT)PBCxV(pdK9xHlf4h(eqIOSu3iS(Slliib(buiirUzHp5ffccswcypc8qXHyjf0X87ANhq1vOyVYNyJhkiDZFab6p8aBrHO3Fi2BveidVbC8Fe76hIIFRGpGne9cMRWDLSffe8(dHzBFeRArRb1o63Wm51n(bEyHjg9i(psrXp5Lcp8tyUNKLKI8jILR3JzRxxijeze4tSFuSFQVh2o(Vq(4BdTfC7WJFbbGzQyWENFiHi)E0VFpy5OpjwS)NbO3WcfyzFeBhbRrcJ5yxSxssgwHjCEvuimqd8g7sqODIxG3kYyC0UDrHEHPtbF64O1GIT8EeX7jz6oSHcZGf5wrN1zGif8ZU(j7abWbm2op6bI8IVm7N9xVi)MVB2WcNTI73b9cYpGyQ(F4i9Kfx9QFqGtAKdiXV4)IhMsLeafa)aLCjPzetICQeT2b0phWjlb9SxOCsvEhoL2gH0eMwI255GIt9tsLtSTG30wWgwsSHdkVYguSB5Vg45oe7omTgvN6g9AOyUNSbLM6f7SklorGvrntWJrG)g2QNtGPz7YVsnYQG95J5jPG7Xpd(xGTDTZtRCxCnwuYV40NdHhFyX)y3Q0VTiXlnfMbNmL5XDY)7HC(hQveBfRs3swxYb1e0Etaan0zxe(AT10urHE36iv4QBGU9qzGIr78DDI9EYl0lgPvo(6mwF7vOqNI4Z5UR8utHpl80H(pcc9)NxdIw(ZG0hVlXlN2m)oHOdXRpmDJ)3Mn9RZ)pi)JTOVRNvnuO5TH3I5IRhcI7UkYpWbwR3lmPiaPENmrpPuxTQ7iFTSHPrp9uaiyL)EsvqyCyfhFyucbRfBHu3cVVJVyLp21FcYWrWIdW4X(YlV7LDoLlppwACFWHWbEcxHct9fFGheV0tXdLNkbnqFjDuTktuwGdeZ4z(vygvY69SZoHhEhKm14cMu(4QCIJH8HGBA9b3AtPaHJLbdly6Wb5JfFACouTaN8CTMZiflSnxl8GaiM7AgYTyqLsTY7ZjbT2ZMWIjzB3cRPT2lytwiKMrtgLF9HSth8dHeMdxv41cpjKOhAlKwUkV2C28sKV7ROGN1YNIYjsgMefevXi8Akp9ME(4VLZIvWacPEmloe7OLpJtp5sYwTk7XSej0mffGZi31d(h(RCGYstN6fIhuDfYVSDQf(WJbZwfdtGkxHjp9mn(yHEEUjSpWWb5eEkpTM69DVvzPkM9I1uu82iopHs2MNwC19PCvxYO0Z(HYiwPKYsV8fXyydMa55vms69VxOyjzLHvqfPo5xaMHcLKGBuXc6D4S23lWLpJuQcajU5990muqTLJYJAjnyK7wucmroXz1g8nwN8kwtzTFmXfOqZP)20u)TEojGxP3D8xlg9cmVeFlvbnPfulKz(GBmUHfK8jYR4EA5VHl6XeYKB5wuSI5JrbPITBuI5f(eSoRBTfAXTozvDwQlCFoFPlrITdgYy6QqflQnCWJrjjdhKpyo1pXH8VPssrM7qm5VDdt(85R1alRu5rtLKQ5CnitXYCSsPFyMNt1JAOQwU4woblwF7M5NmMavQ5JbrrUWQYXVXpHKlfIy0kFuaeHjj15v)qWBA4i2POLzmUFKb2LrdQK1O4uhCNTQYGlWdMHnUs)lS9G(pUiLUkjxwisQs6bY0ZOtnfmxQZJmtPn53CGYNeUahvJjDnPSptEbK((KyOdRaXEiTEnusI)tq0P8(YS4NkP9pnSiMMqoxxjmpEdLyWvEoaS9HW)7qOgS0NxvyVANvLx9qpFOuJsAZRcLxPTIpjwdqNYLlnqY5MDHI8uuCtvijuirK3GEjAvJjTrGxvCXCfzznyKjKt4YNqoCWiSGbfj5gLoTMKC3mrP7un(gfUoa9uCXs8giwJkYPTyDzuienlaYuAkmy88I57hveNNMLqEMBnZDi2Blm2K8TfFzCvyjgnvyag7DayZFXaLtQu2uPWXAPlPr)1Qf0gyOobHBl6HHioSywB058rgCLfgQ1CEvvc4qg9GUc)DlUzVAVG2i2RIIJZ2HVQHITOjiLbqO0IBiK5s1gez(9QHXMJonE42n(G2UlWF9BfB9GbfuyKMtRcQC6p6POW3kQdQWSu)sKAH4FoOu(TIFmYvK8uKGnIFS8lL)C8bWG6(knieXsTIi8sqbTUVvK(rnJR2uSQrNZEJV9UQmZjx9gSwtrKHeWtDl67o1)TB6GbK6xKgd16uSyMxO3wFpGWnxUJzXUkjCX1cM9tYBOJtXn0azMYlq3fKmD70Ka8o8)TRNTVOKn5bT0R0TWz5rpykx8Z4JyWjwnlvsU2igN(fLvmKZ0oMIu0OPZeUYNSDGf5UDyY1qDceTX9RfXYfmBSSDhcMuEUgLx0(wq7PVQG1LxZGnPzGc7A1oG8Lz0DaPwgc4nlzDuCEtWgoauHxWt9ME90szVIWW8Q0i8MzdIZA)GaVykPQTXl6BJgzt16nBc9cKDrKUVzgyQy7IMaZhv7koGxfwjIHmi6UYeFR0jiCpK47i5gS9KND3km9)2857hKV0cK3)Swvfg1bR(w(D9Szwopnx8G)V0KklEL7Z8zQ2anMGwrrM2dArCwuTDJyTrnTFccmxf2VBEvwhnNsQxXXCXhfeYtnwzAovePdMTQAIXSMKXYzPHuqr9vpA7tVY(9p5YGa7Galr7YOqNIDOSVazProO0u0QNBtxbmQnUPrHpL5vRlUSjJkXGqlhbmB4KKZ2X338CcRn)z6d499nOSe8TzRWWEVp7tk9PP0ur8gBrmN8wlDkHAJYaJsMuAIAiC3n1ZRM5ABcR4NXYm9SQTEZArNInG922FwdijnhPMnSnVkzb6R8E1AF59MiGYkGxGOzqX4QQ7xPlJ)Unr8jYAHcWqbPAqRQkZczGVMkZkpZScMSpVhte9shulxdOdXtAnhBSGMqEjKyesu7CDSoAvwIPly1YZ3r9A0odpvhcuWZNZYbnUW53j448PfHuAl8CBWNuj7P1ipeqx2lGJYP2GtjIzpRghqLiUNpZgCkc9KACavI(6eBuk8hSZPrZ0q(mF6m0KP9j6zYGltF7ClpbprgQRxZgx6JW5WqqLo2naDACkmO9y5YzV4J5SxiUEWU7QDAy6n190YZBr3nFuFIp1N7IohKsGMFAEQlOtJo)oRfNpLpvm8A(Uy0N5o0XZvrFeNwWSTZ(tvrPD7h9Zsr9MxD5eu0QtqbNZ0hX5MqAdITKFNN7VSGcCVCgjm381lNrcnBAYftVHM(2CYi6POdcQqVVofe8TP(4E2h44)P4jEqZumteEH7YNPz8Acd4N1Xmft4PBqtNwnGPk6VPDe6WCsgeuWSLI1hX5xG6kCKp1cIR5PDC(yDwfuN1HjcSrNxGEy(VL8PTNgHEhgfN0bWtCsVbzIt(aakXjFeWJ4KptGIOsH5WbfIt(8baI6ePwa8CMZ5Jlyho5qdXHtoGaB4Kti4muMS2cFPJLW03OtNHqx4KJaGfo5qbtHt(8coHFmd68lV0Far4Kdd8do5qc6GtoOqn4K(aGbNCeGvWjhEWeCYhaecoPhaoWjFQGlWjYajqs1lM0TkvqdOOSU1V0DThPyeHLKyHYp1BBICXJh7(kn7GxwCMOKX5E0HC)IdlfyP8w0)ok2bhPrAsUkLmXdbjG1ak3yBwqQFzH252KGON8xPLQBGa1SGQy1XG4UfFPmcFzjwdhj4wi8CkeGkX31J9KxjIDS7mj7URwqfckocfE667DNW9YmlpbwZys(HEK)yo2ulUw9jvuJkPCCPyebiB14rDUV462q(AJ3kO(D6OE9oboYWtmz2UX7hWMEfD)2RccRXSjUVNwycwfffGJtLutW53u8HJuTJ5JgX769hMp(kvEFJ)21Q3g(bIEAWImE8EvcQKNAV8zDV6NUXpC(yD(OAMLxJyAg28qXKIIr5lmns2(WuD4BRVbxt4)zg8zD8D8dhA0TQeARjpScA9dYxTRGfjZ4zvEW13gEP8twoQJy39SVmF4A)N2K6uCsrV7RZuX7QLzkPilxeDwJhjFes2zmw8aNaXA8qbdY1h9534onCT5MYnUwEiIB7RIamCTUv49Yo8uDobQ3)w(bdllOquDkMmcxfQHZyUV4OAi04fbgpk)NQjrHfIFRwAEAmzCSm41vz0GrJm4242to23QfAaq290R2RlsUBvF8INiKx03Sdn8XG3ne8saqUgsjrye5p(PXMpUnr2RYtBg5QBQWJEnng1gA0yqSza2qr6CE0J((l1MrUkX)yoQDmNwAGQ3RJCIZWEHMxKcL5AklTqL5sQkHXbL5ax)I5VBc7v8G8j88nLj8owGmYECvBQz5xtOQXUHVnFS8RHFm8dvLK63MRDGzIIJUB7guKPthtvIMqNIycJe99jqE90vh0IYAPhnGVaJX7BwxVQSWLRakEXoePcmNtcLkb7XZWs1Gl2S1tXhiFIL43viYLWL(1g3WFKInW(y67iuXrnPso0o0EedsyT4BIWlS(Uoo9x58A5II4xjP(yImJLG2INfYE5yA7SdLJ2IgSlRs9pz)lGrrJFumvv6tjO4tUZ4pusmAhALFkkLDOJA7MOg0jo6wWRNFsAcv8INDXeAKjuC3PSvp6OnOrAylUEyV1FSp(gKv3CxRvzF42zLRZWk31AvABNAPsJU5M2opy0OY(TDZxNv8Iev0h3B)JJ5BKRTDYD59VaHza5QX37D8MEKG)SWtTtW)4Vt(UZxSr4l)pxEptCj8fl(IBd3czTt4HJ9t9I9H)sLvT9rS6Y6Mkcz1YXkBJzTmfm6gArRwp9d2QQBY5NdZ6xm1SsxJ9Iz1aZ6TnmRmMSJVQBZ6Qh2fw7ZvwR8nlFML3tYEbhRagcM3yiGE3uHQ(WITg2EFurGPeRhFvIEuU0K5ArxwuULZDoSRkdMN0L33a)ifT8BPnJXlI1SvYbfVNGefS5BmwLOv7mvkA5QsjOcEcTua(4bmXHSszdKIu0sjIaisWWm)SWyikiVDPK0ESdP9GhInOhsdmLuuivZZQ9ZUYQdPjvfiw4MWzPdTa5VZBdynLHpc1FuN6WUpFhs1XIDBuJk9N0PsL764HuDmypp1Og)zjQblIuAPgW)kAuHmLywE9mPjSAa1fzF4r2ndaEsfXqzVZL3ZEWrX3h()iBrFMZrPL6LomSSnGyzxrXsIQkl7IQmHTspLkVnvV(hqlTerljAFZenQNDh(yRAP(Z5RwjQsb5YwIYLefOzIdvEQL74ILkGOjGLrF6BaV0AKIJOYMM6qTn4ThSck3hZ2cLxTflVubMx8XlTdjmBduysgzKLwtnc9J0iHcVyP5mXoXL9Suq8T5GjtC5HD3GwbVEFy4KP8ybeZL08XABCobwbrizrR0jkMzAbOz2UyHnZVZUEU(zVuQgGPjPzinZU88SWXcNb(EBkRBReBJ6Ev1LSzAfSBsKjz5x2L1eem3TTiW5PXQf3ilpvrDUTKmDdr2ma2jzSXFm4YjX0ild4Qxo)(34qVWjauD2ef)mcSojw2MjAxd(aWf6pZmhrdMjBocEsKmzjAsWxPEqe0dnICwvbX13)5dDejwpzPEkE7SAPjSn4n5jQrvupimfUpjdiYsUT97X0LrKMJin31xndjYACApfHHSjxMMkldMHAhNjCrAVmPD6phBmfrAtaaVYkKmdarjIKSCcPprfCF2wPI9E7jmfDVk9Iez9lQBNO0jYMOqc31yctLLaK6S(nHN8t2zMyZa9OeXq2HKqtpZnqoiKx2s(Q6tTb0UpbOuICAuFDALKkRvecKrt6QGQwyq0ePRkvH(ODuvmbhtjIISOXAlI0cHHVcqZQM0WQ7W6XTnJ4BwMxMOekGHucNB5XyPpyTSO9sxkvhOOUKCwDG0hqzGul4m6WH3yKfBPmUg4KPSdrnXJmsQbsuNgOPQiftiQQsCWvrZO6OSQEc3eTvjJcs4qnCsvpP7mkSILfzRuKWc2tYLf1S0g0zflmnxxrwsymObgROPhcR6oUTIfZMlR0OwCS7DLq1jek1mtqk)rKq1J5tbyv7nE(DfTxXcBZvqAy)U9yz)ymePcoReneRVotyc)gc9RYLe(hGinslvOcwwLipgHMRIXofcNBguTPDyEVlme2klURi0Z0oh3JdMZsuIMH2f4ABQEDOGJwICQPDISJX6KZ(tYOivRyOQLi4Y72ij3j4bDvkCTfdBjmxw9euuPv(cLvGBRXOBlHLndSRAGsyt27XHhkfub8TePwte(pg3lscJYcYZKE685gNEQc4YLWnzbXv2H(2HJUe(jn9(gaRRm(Ana7s4Q0oT0eXDnKT6rExcBL2Rfku8QHF5LhYdjVeQlnX46y0Rgwypq6syU0OC1aV3ddVL20eoK41uV32HUVeHrwFpyqoxDsrELinqAxcXL1jJky8vhTPVFbDgpGLaiWKcsL1PIMG0jFoMcKEAdQ3laHGZFVxDWG95Y7ZFTBsv02APfjQpNSebGjmHxM(cHsrByrAzT30kUoblJKSWiSsQoK7xQbbXeMA6BrchgfRxFAgAs19RWzHzOwdMPr4QSysLaDkRCGV2bawJjYrZ4tvCTGaThrJRuk2hO(7FixRyR4FtDYEqoMxaKFW45AeRmZVi4o2o)Icpcky0Gzpx)tLo63E2lgJRiC3Y3kaBqz52aZYezsEZvvT5p1PrZyvcub(taLM376dcGlRcXLT(vsLy2LhsqfMlBORufmoGTYYsD0Wyz1KkjodsZFKb0IRn8kBJ13FqH1zISkl0EvTzcLub498XgWNjIVSmwf(Qu3RibnH9kwqO)EH85fIpjVp(3kllA17JwnhW5YYWvZoIvNi2uSD15ARhqCAc3Lf8xvP(M4IvfeMBWCVwSOEz93K(Lx2FUl7p3L9N7yT)sx2FoTCZudr6L9N7Y(ZLNzyxA))L9NRls2L9N7Y(ZDaDVijmEz)5US)Cx2FUl7px6L9Nt3(Z1eG8sfStDksV2DlkbyEIZQnyAtECPXNWl8jQXO4MouET8E7Lao)E3XFTQotY3SdcVLfLs0lvGia4xevt1V1wkGvqziaghsqq7hgJiAamF1xFRUoQFvG(K89EAPIUlju47842h2xQR(7t11NOXozZ25OBNh3(q(oDDKNsAGY3pJBPY3tylGhDPObLYp0pk)s)O(t9t7(w)0Hp2phZV2pT9Z9tB(E)ikSlZWx7gd6VVOpvUynEB0QDcoKl)9)h2hr5XuB7Z0lmD5d7dtGvM35rgbiv6PSOxMp3ohIFWMuw7Tw0IVMDh3jJ9Ny3MjP8ZImlTGUoLEO4VXDM8T6t00BrZgTur6q4aJvM8adsXDDvLTsTdTcI1B2V48D(VWECTQK(pHbD8HSs5fey)ccSFMcKEuIRbb2TYJvGa25k4QjTYIqj8rRViM8JQCFRywuXODkx9wOWQCYp2B9TYzqrS2Puv9wGvHUGp7xWND7WNDR0kPsxtL5Jhn21uZ65hsTBLWkAAhFo3FuOYUUc(VGz7cFUpLy2(poMCDoZk6uqVIE7IQ8UL2EQx0jdoUBLklqJfbrxTs(poy2U(iLxq09ZZcrlCv4F7yK966qSnNci6Uv8xWu4ZyOB3K1sUGT7Lx6c2UtwR6c2UljKxVG8YNVGEnX6DbB37xJ6fSD)eyeP5Bq8baB3))hjezaE6Zi2g1o6z7oP7QqwTJE2UtM2jMz2rkJ9ONT7JE2UtHELrpB3jQwErmEccDaRpS7SDVeW1lMbO9XJhPMDM5KzDjOHB5dSxLPweKLjuCac]]
)
spec:RegisterPack(
    "SM Ruin (wowsims.com)",
    20261204000,
    [[Hekili:T3vBZnUTX)pl(nkYvxLL9zFn5g7BMK(F602)PjzIZm5DIgIesIruKAiaTp3XJ)S3fGpbccqc(GKLv4lAZDIe7ty5If7pG9MF58FB(9oikE(pD1SR(0Lxn76zZMn)E6Z7WZVFhYEdAf8h8rBH))7)pV(WVg56)6dJFk4jI7wYu7GTNZEVN9cqomATiY1J(V8NVqjzj7W2ZV)3)(F9h)5)())Nrlx65AtDd8NF)AxhhC8WWeBT86ZV(aDn(1hs(TlwgeIFeh(6do4LOip6Rp89)Yp(6dWp)6dcKiY9cgRjx8ek0lWEZfo7ixWevhYfKTwHWBnL)xN(hKa)Z)aWLqKpXd0ah4phW4Ql51hqoob(Fd8h2GFMm91h()qu0NvinJ)p)RFdiYAkDh5ZxCXkx66Ofmf4cPx9CGMGqJUEXIpE93ELZYLFhq2FeEKNR)kGebruNaM2SlYZJa)aYhKiNi)v4aFqqIiG1WdJc9zskOKXV1omqvBuioDeRXip66)kcmaWa2I8rV(qi2oaKHNbo(ZHoU(OWNt4dybrpY4k8wKTipVxFWpA7cMQfSeu7GFJXKNw76HzctiAb7pqrHRWuyWRyCNerOixUy5GxeTCzIKWLrGpHUbHUuxmZo(Rix2RH2cEBSzpppWmLmvVZ1NtKFp43VhSCzJKj2)Ih6zMqbw2fm7iynicMJDHycjIPWCoBh4tddaEh4NqBc2dBZNJd2TlWh7tNcEZHblbfB(9iUVjz6oMHIXG7ITIwlJarY7doUKDGaybgBRfyqKV7JZ(G7Y7IF5VmBuI3wY7BHEe56Xnv)7sKEYDx8KRNNfnWcK4hDFeZOukbqEWpKrocnIBs0tLGLwG(zboze0gSVEsL(gwP2gL0e(IeTdBHcPUeQEITf8M2c2WuIn6S0NSgf6K(REyNrm3HPfO6uNGN8vZDYAeLIdTSJcjkSkvZe2Ce4VXS6XeyA0U4NuGSvW(45CcfCp(a4Fb22LwRSDU7sMOe)WPB8HHpk5VSZME7DemLcFbtMkmCR4)8Os(hvRinvSsDlfDjpRGG2BcaOHw7cypRTMMCk07whTcxrd017lduiANRJviEf2hhIQvo(0mrFBBKVvs85y31YuRcFwy0(UlaH()ILiA6pdsF4ocoM2c)oNOJyRpmDT7TZM(PB(l8)Yw0xRNvsk0nTH3Q5IdgbXDTdC9SGv6X(KKaK17KPAKAD1YFJ41YgrdwTYdeS0FNKheMfwXYfMLqWAXnqQBH33HxSIN76pbz0yyXby(4L0hV7XDwPlpFU24(GdHfmchLctXfFGbYw6jzqXPsKfOpLovTktqKNfeZyt5vygNY6xe)6eg8oizQZtys6WRYjoeYhcEPL7DRDgf4CmnyycthDw8CXrJZrvlWPpxRBeKI7AAUwSjbqm3jhYnzsnJAPVNfbTe3KWIKOTBH10wI9wh5dPziZO4Nps8ZbxFiHzF7eVwyKqIEOTqA5v51gZMhdCDEc5TPw(KSDcYisGxqoJyRPS6565J72swSegWj1IOqFMJw8xC1tosKTD0IiIgAsrESmYDWWFX12c2nkDk2NnP6OKFr7Qw49pemZoe(akDfM40ZQXhZhJDiIdy0zXeEAzAnf)vSDeTIVEzAkkCBqjpHu2gNwC(7v5QU8zPnU(6iwQKksV4fXeydJaX5vmw77)IsXsZkd2WosTIFa8fkSLew9jUl7nSw6I9CkNrAMcajUH)knc5vy5O4OwAdg5SfrGpKjw2RzVyrYRyuXsXDjR(SiWJQwgY8dW(RG1SCkSOfRme289SyCOZy(MTCdBHjdzCwe9KfigD2Iacz0zXgMPUel(FptssYcgIVD7vc5ghh3gcrN7DKjj5(VsKjzjdrP01pcBLpudv10fkIjyYAfxDZ7gtqvQ5cVGahyfUWNl7CxA54qKTlYd(ALqTEY1h8Mgnw0Dpn7RxgBGDz8z5YAqi1IvLO8SH8WOhHeHYENeBpO)NNKEuUKRlCtMsIbzAd69Mcgl1Xr5YOn)3SGTIOCXImnMxbI0A2G941qHyOdRcXEu2EFqeI7kFStCnoU7BsP93mkUICtvY5IkH5XBYig8KnEGT3h(F7d1qK(LvfXN2zv5jmAZ(snsPDzvi9jTv85XAa6S0neBOKx6RluaUInkKXQ41Py5g1wgL)Tu(NVcXv)YDx9ssUzjRjI8HijEWk(tbdXM7U58wyHSdcdJ2XEQHITQz20PTmAnneVfm9KBVlnbU8hXctLNyx(VNVAW4eZ9lQh8DZAJII2Ud2dZZjfp1GuImsZZYJBbYN7XIwf4)CsMCjMLIpINnx5XbBgzR6HXFIMrTg9yGT6Hf)O4XvYvJL5AQbHlwvRikFeKsUZZjb9lyCRDHTc05K343CxvI7U1bj1hP9wNersGyTnkQlSVqgcGDxysPuP4dzpOq0HSFvFSHcdSDrgAO6PYr0JHt5Txo7ffX14oiktzQKvHp)CyvEH4)2pdP3LiEeiQ4w0xTk(BxzOjsLhqwmiAiSBgMa9iMvULTUyGW5rM4zyok55obubt5DxQyLMc2SwUCIHgiZuEf6EfZ99SM0cpGfWw5XHByOS)oBRg5sETl58(FVujt5cvrjoYsFVqRc330kaOWl(uDjyvLfpRKXvfDl9zgGbWzvyxZlW(hNLvG9cPVXQf)YGW46cn6mqfEK5wp9YPPYEoHbFwAadRuqCw665HdZivH66xFLLKZjPB2KShWbPkdwgdmvIfwsH5lt7so)qjwjUH0l4lPzDKRtqOuiVJX6nyVWh7oBg9V9MBE5SXj7fJFKPsQp(5DYvRi2sxoBwd)InwqH)dLKB7ZDKUzwvi1iSp2GatlqRkopwHNWy1wlzBQIaH5Hz7MNMUONzJ4j2MPzhYa(dpVYucAELSvzOoBSiV5lVFAy6oVuEkIJT9jQ0rpZkloqenWcrPi7nTP0agvbnAG)QiCHcOjMqHgdswEIGzJLOt0UYLSmMW1Mdu2aWFDnkIiNsRjcJ47UXLNtQS0KtCjKUkjVfw2wP20MVcnrnucSu98sU4EMWQYFyk8vyET9M18TGyc31TjdfsLb7TOQ9M0I6z0afOurmuObTkr4gidLtJ1SmInlh169(ALNEAItnmEyPqTk5LsIXjrbWExgyhrmnuAlb9TywQNGq9QqbpDa4n7Z0tpyDpDkargTvcMB50DeHWnoeqxkF4bbk3skHieQ7tLiSNbYTKIKbF7Euj6lyCtf(9g4TvNvxti)baYwfjb295WJpaBZ2j2amTVnW0Qov5U7Q9(W0BQ7P4wz6UTPTq0Mknzix2BIYraaTDu5u5c(EbEwfX6nbu2MzGE)coBNxkuHMFebnBwe4tpazpD2fuY0BfWW2hlKQWr9Khe2u72F2HETyLEgaCTJaUwYT6TaMvT1vTH87ebHqDBfFasvngS(bs1EYluXM27l4tlxfXdlOPL4)7rOs7byJuccJPfqZegu(JlHVKuclQIK)BipFladvvDdANy3miqvNeA748Hc4ZEWV1i4o1gg0yqo792F0Ko00JM0BT6OjVbn4OjVfT1OjhtnZOkfM9xlmAYXxJlQorQfnmgZ58HTjfnzF3AIMShBirtEh1gI0jRTWx6qjm9DxLXWwo0KdqJgAY(Q9cn54TPc92mPxE5L(Rbcnz)02GMSpBwqt2RTiOj9rJbAYbODanz)3eGM8g06FM0dn8NjhvT5Nj6AUp8DVysvwQQL(OkR76x6UWqsMrkS5bnO7KfHkTr4wU8YG3icCYCP8gnSanR6ib2j6wbiBDHUmI5sXBjgq2sUEWxAHrQ2qszjQ0VyjsbrkVf9hbHwSOTAt0VsjR2t03ydoBEJpBSjVwLhHVODN)Y40OckpBCX(U9XPStjVYogB1WhdoiCa9pxe8Ikn86ofI6TOf1uMXxwxkyzRrFAY8JHI07hJVQtoPETmN7hsJ(H8Jcdu9oz4frCUGnpNZShzrDT3ClSn8xsoW6uQJvYz5j9xC3IzvuZXf)L7kp4AKdn3GbLvgVgxjLhxLXn(mywNaR(OPnwr9JLzK4ZmGtQozwJB0biRggiU7IXIWY9XzJw6UAn1kH6F5tZuqkfloMsrDZW1TiyrKoYH9Ty5MllbQW3qAZ5z)EJo3W6mxMlAnCRzQ2XNjw88CGlb35ljhpGBv8cSJhaOKZV)rirn4Hs)7NblFyc7FMn4Pdd)HFI)pGhjBrz(pm)E7qinSqx087lNACM42MlDu6)Cim)Eb5fee23cmXGcIQKSKoG8RgtdLV3(lRZirPu6wkXu5pkPYQUCsGH5MtcJbtHVwsHfsQM5fKPM5BGrunB)bER9N4TMCK3KUptmf(gdv44Db(EszR7woX0(p1LWlQoYTDnXVcsRUiukhAwSQRyk2F7GPynitZMPCIdTOY9ThmLZGSFBMsLoSIk03PzLfX7kvdvZQUZumwE5mn8mpNOUYrXtrqUrVq6q1LpKodltb6uQbQ8cACQ7gE2XB8HhxWVjBifDyUuoxeDHTlC3G6bBuLhk52EQKB7XsEFERRAZ1UIpZiNY0FEm515mxqgL8NLZ7QZwnDNVQ6esHbijIYzk1xIOz7T2OBOudVIs5AD6aKu5oLEKkx5SRS1H6oB13we58QufOUWf5IhnU017IrUCc3m7QkxPJGB6L(v54gUoLZMcnUcVK(w(R1xr7Q0Y51PD3KzWw9EAdws3lmEjsKZQ80C7KjUkLk9f3e0P8sv4P32Ri2jsQbxPRSBPLIuLfUBxKddU4uctcVn3SmUProxZutt(HMQ)nozp4DWLnt(Y)0WRBg3glNzAHd4fBF0ZmZL0Gp6n)oOXLm5esZsHLDc47brOj3YQswAfbsF5n7IwXnxYjZMBUeQ3FNnAD7YQDCBgpVC2seJVWA85aDPp3tUSCEiNPP2sJKF92AgN5Crxj7YRnB814sfPn5oVKMlRz31nown6QOx2iYVzATvQeF3E66Vv99FJRyYzuz4xUMOqkHiKZuDPDuD9rnHNL)Mw47xHBjhxm0TeFHnC2kXq3ULuiEMSjPQ2LfxtKxinZGkwXLoPkMCz64IIUvoLsdTtctFC)6QiLAUE0YL0mrlQ4o3XzDJJKx31WBod)173vSPLoxXraWqLSVoxa0bG))HbG)Zdrma8)XUY2gG)lN(wbO1BKdDJqyUhoxa0YW9xsDkcM((tD6PtdaTmi)LuPCO03FQthX)NoaTFVaTVzj92Wj9Jh4(Pda6xB(Uhpa6B8MfovNjQWlUL7XRHwQgITpvb49PcwomV9Lu9gcNpvbK9Durv5NE0dIpTNbQVrwStd4578kUkSchbq2thaL)KDREjodMbkFFSiUcx8tyS6PdqXpaf)au8dqX3nmK5MRwIBrdnAdqXx1htngaNMz958yakEDI0au8LuiLOYXz6au8dqX3fHzakEdyAjO4HfPqrGuRac(snBoEiVmgxOZ0v52jLBgD845AuhPwPRkftzl1LBJQIMbfBXU1ty5wTlJd6(KQqtYTEsVTRTGxMSOpBuHo9LEzPAw2KwZltyK)WqxoacTcorrR((xMWaBzRQLjMYFejT3cM7DUq1P2tRzMaAzeqRAyUzDx3MB8C7AR(LjSYjHjz)U(qz)emeufqHkjwFAMY8nnSV)QxskpaU0OfxZ8EYRg5XOw5R629cNZYbvLTd307cdNTARkIIwNAZCCpmnCyUsutzhUEM561(QxeZLt5W(vmhxNC2FswwBkwDFkMl41K7emqNkfU22aJ5mxB2tPTKy9luM3zJnU1gZzPCG9QMOuw(WEC6jJcv11J5sDnr4FBCV4jmQliVq6P3CJXPNwrVsMZnDbXRSIJTRjkZ5N2D)k1vL1X3g3DL5CvxK7sTBzdzB9TDzoB1UZ0S(WCn8lEtAL7hZCQRnX4InO5AyrZ7IYCMRnkxHo38(H3ArdVuBy2uV321AN5cJoSMfABY1jfX7erQnlZjUUIbM3dNRJ2zhF4o3mO10nO5BivBfcLAp0LZXuH0NvF0xu0EOJBREwS2mDAJ1JwDL8uVjX6ZjJOOtsZ5LPhUTYaqNf13WM2mNDYXUA2z5UvS04JpUYdvqRyPPhG7SExDLCKtst3RUytPUA9O0VuOHwZzQCSjDmTuhVUE9rFtNWK2wDF1DRpODY33KwSSq4l1NFEXl0)hLdrBYSYBwRVU)691hlZm67RExlVOKjZmVj9g7d8NugO89XmJ6Md416BOiA7E29z7ZwyXlHtzKKmkVcFUmQewVQ4crx)39A9TwTEPTBlmJOPH(CT(2uwp1qUfmd6AezxRVrK1521Do7v3)RUw3MyuT53(ThFZzVEOUQeLTczfCTU9FOgo58t)tru46ZUcED3vgUyRBNnQm9Ml0gwfIB0TFLQQ6HjtRJQOrIxBNeFEX7m88bOkhGQCaQYdfuBdqvwl3m1qqhGQCaQsUm3jKqgGQSls2auLdqvUhDV4jmoav5auLdqvoavjDaQY6GQuUvGrvaAzfPx7SfraMtSSxZOnVubadqr01SjT)jEJRN7Rpm(FeeIHSNJRLW8)3]]
)
spec:RegisterPack(
    "Shadow Brand (wowsims.com)",
    20261204000,
    [[Hekili:T31wZToUr6Fl(fnsRMil7ZrNDYuwUQKDRT2KD2KuXtvZBIgIeYIXuKQ4f7J3sL)TVnajbbjUYls(YOhsgF4L(gA0OB0GFA1vR(1v35HsXR(Bxp)6VD11Z)685ZxDx6l7XRUBpY9r0dWFeI2b))3Tf5f98R3)NJrHEVE)4NJEoXFxYm3ODtip8lbripcbxN5hK(xcxTwkTt2JDxD3V9N(N)YF))4)5N9W7IcJcIE4Lv3T13ZdN)A4ex9m8NF9(0T4xVV4AxUjkg)eo(179WBqzbPVE)F6F8lVEpC5xVVjDY8VKiejx(mkoiY9Xl92NCjrO9sUKipoj0xWzn55NrVXS)vsu4KFeykCTKaqRacLgrec)KxVh55ff(dWF8i(LKzVE))jkf9ZseUX)V)LFfiY2009j)8Lx(GF62S1e95Ygp6eGMGoG(661F5R)01EB28hbY(lWTc8dFairuwQxer52NfeKaxGQAEzHpGJcbbjlbmobyuCirsb1n)P2JbQ6IIXLVXwmkiD7FabMc4f2HcrVEFm2ncKHxao(3J98drXVuWhWGIEIWv4Ps2HccE9(WSDRjQw0gqTJ(vctEERFaMimXO1K)iff)aofE5hiCpjljf5tflp86SnBkKeQmc8j2pk2p1htSJ)tKp5Xq7a3qYGzqayMkg537hsjYVf9B3bwo2Bse7)ra6fIqbw21e7iyns4mh7JXjjzefMYz3OW04iG3rHf0obhGDPJXr73hfIdtNbE4XrBafB1Di3uFWipBpXqryWYCROZMmqKc(rp)K9Ga4agBN1yqKx(L5)O)ML5p8TZhv43v88oONq(but1FvG0txE5Z(bboPGxzw8t(pHjuQKaOa4cmYLKMrnjQPs0ghq)CaNSe0J4q1KQ8jCkTnsPjmlfTh7GIt9tsvtSDG30oWgwsSrxuENTOyVYRgG9grChMvJQZGjIHY5omlnnfh74MfNiXQONjKXiWFJy1ZjWSS953Pgz1W(8X8KuW94hb)lW2UX5bxVLxreL8Bo7Xq41hv8p27MEZYeCAkmdozg3R7K)3Je8p0RiTvSkDl5DjVOMGoycaOHo7Ji3RRMMkkm4whLcxDd0xpwgOy0EFpNy8d4qCmYOC8T58(2UOqNI4Z5URIutJpl82H(RbH()d3GOLxgK(49j4CAZDDkrhrwFy2w)BMp7Bl(3O)JDOVBMvnuOfDH3Y5IhgbXDDJ8dCGf(XHjfbin7Kj7nv6Qv9e5RLnkn6HhcabR86jvbHjHvC8HrjeSwClK6o49D6fR8XUHtqgngwCagpouE79pT3PC55jkJ7tYodEdpPct9fFGxKS0tXlLNkblqFjD0TktuwGdeZ4rXvygxY6d8ZoHxEpKm1KcMu(66CIJH8HGhAZr3AZOaLJLbdly6OlYhlE34COBbo15ATGtkw22CTidcGyUVzi3Ibvg1kFoNe0gCBclMKTdk4XzdoyBwiKMrtgLF)r8th8dHeMdDl8AH3es0dTdslxNxBoBEkY37zuWJg5tr5ejJsGAXQyeznLhEXmF83jyXkyaLuRZIdjoA5Z4mtUKmx3S1zjkOzkkGKroT0rFxhOm10z4qYGQNu(LTxVWhEkyMBmmbQCfM80Zm4JfIXEj8VWOlYj8mrAnd)DSBwQMzVenffVlsWtOKT5Pfx9CAx1Lok9OFOkIvkP80lFrmo2qiqEEfJv(8hKkwkwzWfQi1j)gWmuOKeYgxSK9eoB8XbEIzKYuaiXn83tZqb1wokpQLYGrE7qjWe5eh3TKhSo51Uc26OaAvtf6o3vNL6Vd7KaEM4BLD3y0tWStYdvf6KvwTCttuCC2EAYMK8kYR8Ew1vjL)ydPYTHlBObIwqgXWHpaR46vBjxYMO4IRXstb(Z5lBXsYYQwYy26rflVn6I1rjjJUiFyDMFId9FZKKIC4HOZ3CnxM95R6alWu5BZKKQzFnitXcE8sPFyg2P6vTuvlxMlNGfR0D9IpmMaDQ56GOipy954xeNAkKmrmY1hfaXAssDE2pe8MgnMFYAzUJhgBHDz8fvYAuCQdzpUQYLladZYMuP)f2Eq)NuKCxLKRkyjtjXGm9i6JMcMl15XOz0MEnhOqkPl1X0y6(NuUJt4a6oaLyPdReXEeRYnusI)dq0P8DOz5pus7FyuzunzCUUsyF8ggXG78yay7dH)3Xqn4PVOQWF3ERkpJrpESuJsAlQcL3PRIpnwdqNn(XylLCHzxOiSMYCySkbJIPBteQrkoQzfBokmdcs)OSuN6zpM3rHY0hlmq1VzmEhW0KBUE2cwywEXHlq74cn5GShJeaz58jDWo3(12l0sOkG4ONaxb(CvQLRmP3gbOY8nk0)IN(PSaYoyT2pGSh(uFKlKK7Jg1N7P6R2tsQ3sLxWhRkmAvKBULuVD51hkmyfsmmS7SjasvDgiDpUCrxe7653zHylBsTywHLEJL5OYDlIjUQIKQRREaQXl3TXh0U9qX3VuSR)wKlVvAoRaK1OqAWk0drHVuucsHzP(TOLHi(Eqv07K)A07O4T2IEkYv(RLFR83tWvJuYvPbHkw6veP3cQL07LI17RzCnMttn68P343Exv)D7IiTkUhMMc5PKscZhz3O2Sr2vvpxS2l2TzITu9KnWhqwp4MRMFqsCe6aI0StfSk1wS40O8CXBDFbYKUq8sGOq7qF3P(1U2stKmpa2C(0yOWrIa9eMSVC78XaHRIeqtMFuX99Is5mLlVssK9A2Sog(2sdKDkVeDxZy)aRjDWdyngIrg)iq2pAv1vj5gdX)XVS1IHC(KdPrwg6f2K4(wUzls8I)SUKNS(NW6TGUOBL3ZIMfDHg7AvNy(YCwNyQLUePPnBIIZ3cUrxaQWte36zxnRu2Rim4ZMgrAQoioB8dcWXmsvRbqM3epAZ9gmBc7g0UzY6FNfMk(9WtI5JPDfh0ScRe1qgeDBzwhv6eekfY7ySAd2b67U3Lq)BwS4WfJTOyXj9Y1REtjVA(8wodoxWH)tAs1yrLJ1I56AXhxDKrr2w)SmopwINXy7SEnT5scuwfgUFEIQIUYEJNjf3soTk0BorBkdTFJhKz4UympVPl))50uo5OTdi9YZvBX7zProO0uK7JDP0DR2CZ0OWhYW12Bt(equyqy5vcMnsIrvBpvtcBmNj2lG)(wuwsZuGTry4F2h9P5W2uAQiEJwOkiV1wMxQ20LzL2Ogs75NzE1CZ3SHvItm5MfwT3BZBFjl2WDvfLirQSOweD1YO165VFBKyUgTqb4OGsnOtjo3czqmTx7YG2UCA7YU(BJWxMPf7D6zBamfKPhZkBkQwg7wyzbP8skXOKO2zgytKBwITH974zhOEg4FcpXasuWppNtawiLpFNoGppBUcJ2sptaIPMXFsaYdb0NTg9KCIaeuIy(ZbWrujIh4ZdGGIWofahrLyOonaLc)r7mainhG2zyyZi75s)N6taGSukA36Zwuj970()RVWJ24vDc66VK6uANh6hJE(Z2SGZD6)TPt)YRMR)UAFmm926EYA)D)nmVF6YFpvozd6Fu6XVKOR20z)2zG(42H)EV4Jen)Du)9zX8(81v)ppLBwm8QPx(dXsxsCu)03j)s72V37FF9Tu7Cx7h4U2l4M9w0RELBODl53N02kRFJb6U56CF574ot0lVujLvpu9GxC7DpTDExG)Fe73UH5y2i8s7oMTBXLnmqCYf3mjP9wxsXcTKNVfDuNzPoX9rxEsRDJZNQUNlD)YBPiFC7z(amZYQoLRmqT19hFWHpUP9a04Moyqf303aaIlF8(edlCtFpbgCAfMJheWn99hWVzsK6aGBzpNpTG820Jn0Un9icOBt)abJBQK1o4lDQeMHgvUSeY2Qw595JgqTr4XrbE2M((fu2EBg0fxEz4aGTPhhyxB6YJiyRvr8JbeRvr9EaSAve54bNACc6Xce1M(gaDAthaatB67kysBQkWrJw9In7dKoirtww3Mx6U2RumIWtsIq5NI3LOw8erQSsZo4LfNjlzCHxDKWvC4PapL3H(xrXoKinktYvRKjFiibSgq5g7Ycs9lRrp3Mee9GVRrQUfcuxEE4ixTQ7X3U8lLr4llXA0yjpcLNZGauj(Ey(dIKm2X3vk(oRvqfkY1bfE65JVvAFSYYtGvptuDm8gp(cPL(NT)GPZs3eZhMorBZKdnnogSoAhIlgC9IsRgARZYLx1fYxZ1rd1VTtu3nkkGenjjFaOWik22YrJ11tZXJfDq(dlMCPoFKj3CL(gLEHS3oB)KjtoOtqv8whup34z)0T(HlMyA4VXMnztVmKDYizE5spBKvo7sVDPpFPbOz3hMk56Cik5Kj6p3LgSagIgvZC2XyaYeVcNSoQY3k6BAqnRYbVUiXhAP2rXt4O5AhpRsDVExJvYpvPvpMVJzFz(On(pSn1PWx52VnxhVRwzSKIA85Ty(rztiQ6yB99zvucK16HgvLYUERo0TQmx2lATSMezL6yJfFKg3(Io9FJmV)OKuUTT3qUglL)PA08CWXnz0IVbdyD1Xw8ycnmJ)t1GfDMVHB1(giYJSpeFnfs5f7ZvWaFS4dEGS(0OluBscJO)XpmX(XTPQ((u6YixDtfz0RPXO2qJbdsBgGTuK(mp6X(OC6YixL4Fkh1oLtlTq1h0ro5zwVu5XluBkWQYwDuZBK38wipW6jqDZcJs2uTNF5Ajrj2HDGHQlIJVt8LLW1)kMuRgStGUnkb7WERvfQol5TubeMj)M5qyUi7Ig)xwbLrrFQQJ09q4HODOxTaj7RpOVJ1CwcwbTlHKd9tGSNigo8(TquTyuGZ(ONXXIBTJ(QBvEp9LflZdOSaURw0(JjCrXVQLg1LmlXanv9Pg)KBn(PtQXqsc)chlx)qx0EKRFk9NdsPwpDF96NCl4j2FAOmHA(ImoBcTYe2CxPARg0tTVrAmlVs7Yc8cETnWORd260ORVURJmJhxw191FBEXzoVy3v(61te3EL2U)kRU7jWXhKRg)85s2x2eYVYUm7e8p(B0FiFl2qXv)5v3XntHCZIFYsxDNMf8akg7NIJ9rRUtNPU7tS6LVLMPwDBeCvkyzT0SLVi4BSfYWcGdUbQ1bFiw0VyPfTAHX3yR6j3VRtM1VARzLTy5zZQfM1fnmRLMrUfmRzhBTg1xZHnlDsuKVPqrkxpXETOpRK2XrUJ7sPG5jL8J3Dn8mt2AMgg8l5GMV)gQcM04lXqrdlKT8tPeubxwTuaE7bWRr8szdKlt26dYaSmWWS4tHXOvrULUGy3)2S7(hNDB(6SBGXzYIPAFovV3vwtiFMUaXs3)8w6qld8i67o4xtzeJq9VBsD43I(JP60IgfyqL(jtQuzddoMQJfTRWGA8hvOg8iKwl1aDiLgHLxnx1kMCNcHwYt205E(TF1fqtRdOMg1mm8jo0XJjuHLq6PaI6(WSeYoipsmeno2mgSdQsFP6qE0sZqxavnthWdDkqZKryHcyDYOLkGSyaLtWhAawR1GDdvLTnDKA4d2ayfeQ5GhMu6koP0vGsrhsP0xKxRlqVgDKrvTO1i0VNgj04fRklRYU(naMPcbBaXKTwImzufvv(xDurL5oWWNTtfaT1f7GYK24JuZFqbObZeWRnsj3TZIjZ14DaGTPo4p1CPk5WoVWMeRGgFIHwN04zCDZCsB3oJ(EVKZgG6gvJTTxpFSlWUWzq4WUsnbQY8SpRvkXfVRW(2hJvrVwv6VY204sY0pSuYcSoJZg)2agCuttZ0KlnnvFvWdVXHDJpa4dxt83QNieh1M3mb4AFrZKDFyUDUOwmh3EyJJkzQs3Kc5ldGi0hGqtyKqs41dVzyHg18Pkj2UVFjYmIdl(Y9(2SoPV7DZ1QsOEGCPP8OzwOk3RHkePRDCM2qjvBkz1(DNJ8AYiTnGavzoT2bpDurs1geYEJkWKRRsf)Zoqiw3bD6fDM8x0VJFkNjBJcjT3PuMQknf9BZOn8uCon38xoGTJkgQsjqFnv2igQQAsI4ztXs6Q2IQjkp1dvOwxpvfBW)oQOOALvJjY3cHrmlC7YO3YmSP6HYL4m0zeBuJJbm5rfA1Rb07zZAqopkRvTbfkx(Xey6TIEkpGvwrzGul50DiGtn0LoymUgO2OTM5M4ydDPofQtdu4tMIjfn(O2iD0mQo68zMWnrPpchufrRg(6zM09g9(iYIMtIvfiHOww0ZY2GQFeHPzujvjUWHIm8IMzOpP)49hrmBg0Prbte37kHQxiBNDMGuXMRR718zaZx7nE(9fLajcBZGqnSFF9uz)4mePs6YEdX6BZLMKSLqgOAjr8fOsJYCzRGZpfYJvOaO8pyEkNBguTPDyXGlmu2QkURmuxRDoUNgSkKQendTlX12w96ybJHu50WE(WpgBsohojJHWHYH4qQGRElHO5obVONwHRRyFiL5kZ2SendvVqzfOiAnQiszzZa76gOKUhPd4WdJc6amrQuBic)BJ7fnHrvb55spDXcRtpvdmls5MQG4A3g1UH)Iu(PCFcAaiJQ4BRbMrkxvUrbnrQrlzRzeBKYwvPrxbHJg4xELLIq5iL6ktmUo2oAGfThagPmxzuUAG(4XH3kp6Pci4OTEVDdviPcJQsL5qCrtsrvL4Ci0iL4QkgUc(hnrB2jtV34iPcGKKwqQYDATbSXjMJPePNTPUhKGSK5FMJoe4NB1D5FWgPA2xvLfjAoNSejGqjLx2(PbYqPszAzTVrhHnYufj5HFsTuDKWvQbDLuMA7b(taBlnRpndnP7514SWnuBaOCOCvvmPsGNJxoi37iahMu5Oz8PkUwqGUJeMvkf)laZeiWHbz3MsLS7Dv8xdizEW0HNUJOKPnG(c381A7kAnTQzSqvJLYakZ25Kv4EXWDec7)AZqCkDL6o7LJ4nuU3m(g)qAXOIKVSotFpFIUJ9g3n1b8MT(liKaStDe6nT0Kx9PYtSYTSjw20V4oHHNh0D)tpiEsTnQsH2YGR1gXuWIMliXzPLjYLUXD0oyhkBAtOPVQkt8QkhLRmIqc6PgtqPIFR(eHhuWcLY(oEiqQ77OVJvnBfS9y4PSgaBh8IA6ZpHk2QsWxMP3EH2YIXxOkTDDf)BZW6iDZxnbjPRQ)vzV6Ch7o3XUZDS7u1XPZDSZi3S1qKEUJDN7yhvM7vdbo3XU(izN7y35o2DeDVOjmEUJDN7y35o2DUJDPN7yNPo21eS1sL07onPx7TdLampXXDlH20xVLBABH1Q2Ucs2tTeyca(wz3TApdf3YdQe0oWcro4PlJYPMB7LgWQtfUsj8TWZ2ktoH0cWJAO(XB5K(ZeX7KFaqwPzFMKk89EC7n7NULH73UL3rJDkNX3KU9EC7n5hULt8uslu(HzClvDlELeiTA0rFFupb)wDu5H14ZFIVnundOWj)hNFWoKVsxTM2BwK66pAhvmVcXB4yDQY2PFshPjeR2ptpDAKuAcfwfxzig57Zb7qtSsoGkQDQsh9ySwnY9EucgW6Y)Lzb6eU)kp11cBXv6Cm(aJeUJ4LYZWc8zyb(tkQfXiUbybUvESYWGS(MaynPvvekPVA9fXuFkihAfRfjC2oLREfy8kN6Jy5qRCwKdC7uQQst4vO3dGgCROoBADp)M3pvWdC1I7kphzc9NTvgKoEye1DudPowApTG9cTzmNVZNpGeUvcRSafI5P)wbAWgR(7mKcl79ExcPW)(XKBYzwtz5chuGEB1AwR6PhkH1VlkIhpHwPYY8tE3dQWMSidjGdlBFoSWUkZvIfk5dd0d3kvwIgRXlzOLFJ(kQwc8mie)jTC(cxfHZ3o1eOEN4TqmL4P)jgTHTzD3ZWrC5TodhX0q6NHJ4ZWrSExuvHNzVXz4i(KywpdhXNHJ4QN9mCe3rEkoNMB(7z4iU7QYz4iU0KEgoILT0WrcoItPRLSLCqZ)VXp6h4)69J)VIinMjo)4NS6))]]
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
