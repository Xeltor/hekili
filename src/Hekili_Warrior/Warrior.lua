-- Hekili_Warrior/Warrior.lua
-- The Forever Warrior (Arms, Fury and Protection, one spec a talent tree: Hekili:NewClass): the Classic Warrior kit
-- with Forever's spell data (ranks, costs, cooldowns, cast times and durations from the Forever DB2 at build
-- 1.60.1.70338, wowdb, a cost of 100 there being 10 rage; the client is 1.60.1.70374, and its export wins where they
-- differ), Forever's Victory Rush and Spearing Strike, rage per hit for both hands, Bloodrage's and Anger Management's
-- rage over time, stances from the belief's Forms source, and the default priorities.
-- Talents: the 52 live nodes (a ForeverProbe export of the client, 1.60.1.70374, 2026-10-15; confirmed by the trait
-- walk of 2026-10-16, docs/research/2026-10-16-warrior-talent-dump.md: no Improved Shield Block, Improved Taunt or
-- Toughness, Defiance max 3, so Shield Block stays 7 s and Taunt 8 s). Only rank 1 of each
-- talent is in the Forever DB2, so a cost modifier is rank 1's value x the rank (Classic's own convention), floored
-- at 0; no cooldown or duration modifier is modelled but Improved Slam's (Slam). The in-game checkpoint compares the
-- costs (Snapshot cost= / read=).
-- Credits: Hekili (registration API and pack format); the abilities, auras and stance swap are ported
-- from Hekili's Classic profile (origin/classic:Classic/Warrior.lua); call shapes from
-- upstream Hekili's TheWarWithin/WarriorArms.lua; the priorities are translated from wowsims/forever's APLs (MIT,
-- https://github.com/wowsims/forever; tools/wowsims/specs/warrior_*.lua).
-- The one- and two-hander rage rates as in Taco Dog Forever's Warrior pack
-- (src/TacoDogForever_Warrior/Warrior.lua:21-24).

local Facade = Hekili.Client
local C_SpellBook, C_Spell, UnitClassBase = Facade.C_SpellBook, Facade.C_Spell, Facade.UnitClassBase
local CombatLogGetCurrentEventInfo, GetTime = Facade.CombatLogGetCurrentEventInfo, Facade.GetTime
local GetShapeshiftForm, GetShapeshiftFormInfo = Facade.GetShapeshiftForm, Facade.GetShapeshiftFormInfo
local issecretvalue = Facade.issecretvalue
local L = Hekili:GetLocale("Hekili_Warrior")

if UnitClassBase("player") ~= "WARRIOR" then
    return
end

local state = Hekili.State
local IsSpellKnown, IsCurrentSpell, IsSpellUsable =
    C_SpellBook.IsSpellKnown, C_Spell.IsCurrentSpell, C_Spell.IsSpellUsable
local abs, ceil, floor, max, min = math.abs, math.ceil, math.floor, math.max, math.min
local BLOODRAGE_HEALTH_FLOOR = 65
local WHIRLWIND_RAGE_COST = 25

local function plain(value)
    if not issecretvalue(value) then
        return value
    end
end

local battleStanceUpkeep = { action = "battle_stance", ranks = { 2457 } }

-- The class kit and one spec a talent tree (ids the core's: Arms 100011, Fury 100012, Protection 100013; the client's
-- one pseudo-spec, 1491, only keys the legacy profile the core migrates). Icons are the DB2 talent tabs' (wowdb
-- TalentTab.SpellIconID), numeric: Options formats them with %d.
local spec = Hekili:NewClass("WARRIOR", {
    supportsLeveling = true,
    specs = {
        {
            key = "arms",
            name = L["Arms"],
            tree = 1,
            icon = 132292,
            role = "attack",
            package = "Arms (wowsims.com)",
            settingsPage = true,
        },
        {
            key = "fury",
            name = L["Fury"],
            tree = 2,
            icon = 132347,
            role = "attack",
            package = "Fury (wowsims.com)",
            recoveryDisplay = { upkeep = battleStanceUpkeep },
            settingsPage = true,
        },
        {
            key = "protection",
            name = L["Protection"],
            tree = 3,
            icon = 134952,
            role = "tank",
            package = "Protection (wowsims.com)",
            settingsPage = true,
        },
    },
})
if not spec then
    return
end

-- Rank IDs, lowest first (the DB2's).
local BATTLE_SHOUT = { 6673, 5242, 6192, 11549, 11550, 11551, 25289 }
local REND = { 772, 6546, 6547, 6548, 11572, 11573, 11574 }
local REND_DURATION = { 9, 12, 15, 18, 21, 21, 21 }
local HEROIC_STRIKE = { 78, 284, 285, 1608, 11564, 11565, 11566, 11567, 25286 }
local BLOODTHIRST = { 23881, 23892, 23893, 23894 }
-- Each Charge rank is followed by its Vanguard override. The higher rank still wins if both forms are known.
local CHARGE = { 100, 1240287, 6178, 1240288, 11578, 1240289 }
local CHARGE_RAGE = { 9, 12, 15 }
local CLEAVE = { 845, 7369, 11608, 11609, 20569 }
local DEMORALIZING_SHOUT = { 1160, 6190, 11554, 11555, 11556 }
local EXECUTE = { 5308, 20658, 20660, 20661, 20662 }
local HAMSTRING = { 1715, 7372, 7373 }
local INTERCEPT = { 20252, 20616, 20617 }
local IMPROVED_DISARM = { [0] = 0, 7, 13, 20 } -- the cooldown cut by Improved Disarm's rank
local MOCKING_BLOW = { 694, 7400, 7402, 20559, 20560 }
local MORTAL_STRIKE = { 12294, 21551, 21552, 21553 }
local OVERPOWER = { 7384, 7887, 11584, 11585 }
local PUMMEL = { 6552, 6554 }
local REVENGE = { 6572, 6574, 7379, 11600, 11601, 25288 }
local SHIELD_BASH = { 72, 1671, 1672 }
local SHIELD_SLAM = { 23922, 23923, 23924, 23925 }
-- Slam: Forever's rank 1 (1240193), then Improved Slam's replacements of each rank (1310196-1310200, the talent's
-- override effects), so a cast of either is ours.
local SLAM = { 1240193, 1464, 8820, 11604, 11605, 1310196, 1310197, 1310198, 1310199, 1310200 }
local SUNDER_ARMOR = { 7386, 7405, 8380, 11596, 11597 }
local THUNDER_CLAP = { 6343, 8198, 8204, 8205, 11580, 11581 }
local THUNDER_CLAP_DURATION = { 10, 14, 18, 22, 26, 30 }
local VICTORY_RUSH = { 402927 }
local WHIRLWIND = { 1680 }
local TACTICAL_MASTERY = 1310185 -- Forever's level 14 passive: rage kept on a stance swap

local function rest(ids)
    local out = {}
    for i = 2, #ids do
        out[#out + 1] = ids[i]
    end
    return out
end

-- The highest known rank of a rank list, from the belief's spellbook (the plain IsSpellKnown reads it keeps): the
-- same answer in the sim's `state` environment and in a `now` handler's (event-facade spec §12a). An upvalue, as this
-- file's plain helpers run in the file's own environment.
local knownRank = state.knownRank

-- Tactical Mastery is a passive, not an ability: declared so the belief's spellbook knows it.
local TACTICAL_MASTERY_IDS = { TACTICAL_MASTERY }
spec:RegisterAbility("tactical_mastery", { id = TACTICAL_MASTERY, passive = true })

-- Launch tuning caps Improved Tactical Mastery at three ranks. Older replay builds had five.
local function stanceKeep(improvedRank)
    return (knownRank(TACTICAL_MASTERY_IDS) > 0 and 10 or 0) + 5 * min(improvedRank, 3)
end

local function knows(ids)
    return function()
        return knownRank(ids) > 0
    end
end

local function chargeRage()
    return CHARGE_RAGE[floor((knownRank(CHARGE) + 1) / 2)] or 9
end

local function hasMeleeWeapon()
    return weapon.size > 0, "requires a melee weapon"
end

-- A reactive ability's window (Execute, Revenge, Victory Rush) from the plain usability read:
-- usable, or unusable only for lack of rage. The client's answer now, not at the simulated time (as Classic's
-- reset_precast read it).
local function reactive(ids)
    local r = knownRank(ids)
    if r == 0 then
        return false
    end
    local usable, noMana = IsSpellUsable(ids[r])
    return usable == true or noMana == true
end

-- Usable now by the plain read, not merely short of a cost. Overpower needs the 5 s window a dodge opens (1282733,
-- from Offensive State 1282735); the DB2 prices that as a second cost row, 1 point of power type 4, which the window
-- spell energizes: no resource a Warrior sees. Whether the client reads "short" or unusable outside the window is
-- unprobed; `== true` holds either way. reset_precast's fallback when no dodge row timed the window (event-facade §6).
local function usableNow(ids)
    local r = knownRank(ids)
    return r > 0 and IsSpellUsable(ids[r]) == true
end

-- The client's own stance is Battle Stance, by spell (its bar slot is unproved). The belief's buff turns at our press,
-- a moment before the client's form does.
local function clientInBattle()
    local form = plain(GetShapeshiftForm())
    if type(form) ~= "number" or form == 0 then
        return false
    end
    local _, _, _, spell = GetShapeshiftFormInfo(form)
    return not issecretvalue(spell) and spell == 2457
end

local function warriorFieldInstance()
    local _, instance = Facade.IsInInstance()
    return (instance == "none" or instance == "party" or instance == "scenario") and not Facade.IsInRaid()
end

function battleStanceUpkeep.eligible()
    return not Facade.InCombatLockdown()
        and plain(Facade.UnitAffectingCombat("player")) == false
        and warriorFieldInstance()
        and not clientInBattle()
end

-- Rage per white swing, as measured on Forever (build 1.60.1; https://github.com/magey/forever-warrior/issues/3 and
-- the warrior compendium v3.1.0, 2026-10-01, https://ppach-warriorcompendium.share.connect.posit.cloud/rage.html):
-- the weapon's unhasted speed x a rate by hand, independent of damage, level and haste: 3.46 main hand with a
-- one-hander, 4.5 with a two-hander, 1.73 off hand. Misses, dodges and parries give none, glancing blows full rage, a
-- white crit doubles the swing's rage, the two-hand rate too (owner ruling W1 2026-11-02, wowsims 7c28cfa731 from
-- Forever combat logs; supersedes the compendium's 3.46 for two-handers; yellow crits none): the swing entries' `crit`. Dual Wield Specialization: the tooltip's +10% off-hand rage a rank (unverified on
-- Forever). Unbridled Wrath: 1 rage a proc with any weapon (owner L1419, wowsims ab0f00e4fc: the Arms log's two-hander procs
-- all give 1.000) at 11.9% a rank: 59.5% at 5/5, measured in game over
-- 5,252 landed swings, strikes, Heroic Strikes and Cleave hits (wowsims EV-0148, build 1.60.1.70938; owner ruling L1397
-- (3); wowsims's own ladder is the tooltip's 12% a rank); the belief cannot see a proc, so its floor counts none: the
-- swing entries pass the expected rage in their value and a whole proc's room as its `width` (wrathWidth), a strike's
-- `now` the same as its gain's spread. The two-hander flag is Hekili's gear scan (main_hand.size from C_Item.GetItemInfo's equip location on
-- PLAYER_EQUIPMENT_CHANGED, and the belief's own read of the same answers; the Forever API data marks neither it nor
-- GetInventoryItemID secret). The helpers below run in the file's environment: the entry functions, which run in the sim's
-- `state` and the belief's context both, read those names and pass them in.
local WRATH_CHANCE = 0.119 -- a rank
local function wrathRage(rank)
    return WRATH_CHANCE * rank
end
-- The roll's half-width around that mean: the top holds a whole proc (1 rage) at every rank (L2019 (1), L1982).
-- shortcut: a symmetric width, so below 5/5 (a mean under half a proc) a swing's floor sits 1 - 0.238 x rank under the
-- no-proc swing; upgrade with a top-only swing allowance if the owner adds one (a registry field).
local function wrathWidth(rank)
    local p = WRATH_CHANCE * rank
    return p > 0 and max(p, 1 - p) or 0
end

local function mainhandWhiteRage(size, baseSpeed, currentSpeed)
    return (size == 2 and 4.5 or 3.46) * (baseSpeed > 0 and baseSpeed or currentSpeed)
end

-- Rage from damage taken: wowsims/forever's rule (MIT, sim/core/rage.go:11-49 and 91-103; owner ruling 2026-10-25,
-- "stick with wowsims": armor does not change it): 2.5 x (1 - A) x the hit before every mitigation / c, A and c by the
-- attacker's level only (our health, level and armor play no part), x 2 under Berserker Rage
-- (sim/warrior/berserker_rage.go). A partly blocked hit gives the rage of its unblocked amount; a hit blocked in full
-- gives none (rage.go:112-115; 6 of 6 in wowsims's in-game logs, 144ca5865f). The client
-- reports the hit after armor, so the pre-armor amount is rebuilt as post / (1 - armor / (armor + 400 + 85 x attacker
-- level)), the armor the belief's out-of-combat cached armor times the armor buffs it sees on us (ARMOR_BUFFS), the
-- block value the cached one. Defensive Stance's 10% and Shield Wall's reduction stay off: rage is from the hit after
-- the defender's multipliers (owner ruling W2 2026-11-02, wowsims b3784e45b6; supersedes 2026-10-16). Shield
-- Specialization (a 20% chance a rank to gain 5 on a block) and Master of Defense (50% a rank on a dodge or parry with a shield) as their
-- expected values, the band carrying the spread (tooltips read in game 2026-10-16).
local TAKEN_RAGE_FACTOR = 2.5
-- A by the attacker's level: wowsims's measured rows at e4ef929e54 (rage.go:34-46: 21.8% up to 38, 40% from 63),
-- interpolated between two rows.
local ASSUMED_LEVEL = { 38, 42, 44, 46, 47, 50, 55, 59, 63 }
local ASSUMED_REDUCTION = { 0.218, 0.239, 0.31, 0.36, 0.377, 0.38, 0.381, 0.38, 0.40 }
local BERSERKER_RAGE_TAKEN = 2
local TAKEN_SPREAD = 0.15 -- a stale cached armor or block value, and an unseen armor buff or debuff
-- The armor buffs on us the rebuild multiplies the cached armor by (aura key, multiplier): Inspiration (14893, the
-- priest's talent 14892: 8% a rank, DB2 base points 8; 25% at 3/3, as wowsims's healing model applies it).
-- shortcut: the belief cannot see the priest's rank, so it is taken as 3/3; read the aura's points if a lower rank
-- shows in game.
local ARMOR_BUFFS = { "inspiration" }
local ARMOR_BUFF_MULTIPLIER = { 1.25 }
local PROC_RAGE = 5
local SHIELD_SPECIALIZATION_CHANCE, MASTER_OF_DEFENSE_CHANCE = 0.2, 0.5 -- a rank
local unblockedAvg, UNBLOCKED_WEIGHT = 0, 0.2 -- an EMA of the unblocked post-armor amounts (a full block's estimate)
local lastIncomingSwing = 0
local warriorPlates, pullFirstSeen = {}, {}
local pull = { updated = -1 }
local area = { updated = -1, count = {}, visible = {}, engaged = {} }
local recovery
-- Each fight learns its own mobs' hits: a full block before the fight's first unblocked hit estimates 0.
spec:RegisterEvent("PLAYER_REGEN_ENABLED", function()
    unblockedAvg = 0
    for guid in pairs(pullFirstSeen) do
        pullFirstSeen[guid] = nil
    end
    pull.updated, lastIncomingSwing = -1, 0
end)

-- wowsims's A at an attacker's level (damageTakenRageArmorReduction).
local function assumedReduction(level)
    local n = #ASSUMED_LEVEL
    for i = 1, n do
        if level <= ASSUMED_LEVEL[i] then
            if i == 1 then
                return ASSUMED_REDUCTION[1]
            end
            local lo, a = ASSUMED_LEVEL[i - 1], ASSUMED_REDUCTION[i - 1]
            return a + (ASSUMED_REDUCTION[i] - a) * (level - lo) / (ASSUMED_LEVEL[i] - lo)
        end
    end
    return ASSUMED_REDUCTION[n]
end

-- The rage of a post-armor amount `post` from an attacker of level `attacker` (`own`: the player's), divided back by `reduced` (the percentage
-- reductions' product), with `armor` the cached armor x its buffs. Allocates nothing.
local function rageTaken(post, attacker, own, reduced, armor)
    local level = attacker > 0 and attacker or own -- the source's 0: unreadable; ours keeps the rage near right
    local mitigated = armor / (armor + 400 + 85 * level) -- below 1: 400 + 85 x level > 0
    local conversion = 0.0091107836 * level * level + 3.225598133 * level + 4.2652911 -- wowsims's rageConversion: > 4
    return post / (1 - mitigated) / reduced * TAKEN_RAGE_FACTOR * (1 - assumedReduction(level)) / conversion
end

-- A proc's expected rage at chance p and its half-width (none for a certain proc).
local function proc(p)
    if p >= 1 then
        return PROC_RAGE, 0
    end
    return p * PROC_RAGE, max(p, 1 - p) * PROC_RAGE
end

-- Reckless Swings' charges in the sim's rage forecast (L872 (3); the belief pays them by the reckless_swings reaction
-- and a strike's `now`): a forecast swing pays 5 while it is one of the stack's next swings of either hand in real-time
-- order. A queued strike replaces the corresponding main-hand forecast step. The sim keeps
-- the stack as the reset read it, so the swings count from the reset (state.now); an unpaid pending swing (the reset's
-- mh_pending / oh_pending, forecast by State.lua's GAP AK branch) still holds its charge (the reaction runs at its row)
-- and is counted at its own time, before the forecast's own swings. Allocates nothing.
-- hand() reads the pending swing forecastResources accepted from the regen entry's `pending` (flicker-085); shortcut:
-- it still repeats the core's origin test (newer than the last swing row, mh_actual / oh_actual + 1 ms: the swings
-- after it run off it, else off the anchor's grid), and a pending event is told from the grid swings by its time off
-- the hand's grid (GRID); read the entry's `resume` instead if the core's origin rule changes again.
local GRID = 0.005 -- the forecast rounds each swing step to 1 ms (State.lua's roundDown)

-- Hand h's forecast swings: its speed, its grid's origin (0: none) and its pending swing's time (0: none), as
-- forecastResources places them (the rule above: a pending swing newer than the last swing row, L872 (2)'s opener
-- swing after the combat-start pseudo swing or an early swing, is the origin of the swings after it).
local function hand(h)
    local s = h == 1 and state.mainhand_speed or state.offhand_speed
    local a = h == 1 and state.swings.mainhand or state.swings.offhand
    if s <= 0 or a <= 0 then
        return s, 0, 0
    end
    local e = state.rage.regenModel[h == 1 and "reckless_mainhand" or "reckless_offhand"]
    local p = e and e.pending or 0 -- the pending swing this forecast accepted (State.lua's GAP AK branch; 0: none)
    if p > 0 then
        local actual = (h == 1 and state.swings.mh_actual or state.swings.oh_actual) or 0
        return s, p > actual + 0.001 and p or a, p
    end
    return s, a, 0
end

-- The Reckless Swings rage of hand `own`'s forecast swing at `now` (nil: a caller with no time, 0).
local function recklessRage(own, now)
    local stack = state.buff.reckless_swings.stack
    if not now or stack <= 0 then
        return 0
    end
    local i, g, pOwn = hand(own)
    local x = i > 0 and (now - g) / i or 0
    local isPending = pOwn > 0 and math.abs(x - floor(x + 0.5)) * i > GRID
    local before = 0
    for h = 1, 2 do
        local s, a, p = hand(h)
        if s > 0 then
            if isPending then -- the pending swing: only an older pending one is before it (main first at a tie)
                if h ~= own and p > 0 and (p < pOwn or (p == pOwn and h == 1)) then
                    before = before + 1
                end
            else
                if p > 0 then
                    before = before + 1
                end
                if a > 0 then -- the grid swings in (state.now, now): k from the first after the reset to the last before now
                    local k0 = floor((state.now - a) / s) + 1
                    local k1 = floor((now - a - GRID) / s)
                    if k1 >= k0 then
                        before = before + k1 - k0 + 1
                    end
                end
            end
        end
    end
    return before < stack and 5 or 0
end

spec:RegisterResource(
    Enum.PowerType.Rage,
    {
        mainhand = {
            swing = "mainhand",

            last = function()
                local swing = state.swings.mainhand
                local t = state.query_time
                if state.mainhand_speed == 0 then
                    return 0
                end
                return swing + floor((t - swing) / state.mainhand_speed) * state.mainhand_speed
            end,

            interval = "mainhand_speed",

            stop = function()
                return state.swings.mainhand == 0
            end,
            value = function()
                return mainhandWhiteRage(weapon.size, swingBase(1), mainhand_speed)
                    + wrathRage(talent.unbridled_wrath.rank)
            end,
            -- Unbridled Wrath's part is a roll the belief cannot see: the value carries its mean, the half-width
            -- (wrathWidth) lets the floor count no proc and the top a whole one (L1456 i, L2019 (1); no optimistic proc
            -- modelling)
            width = function()
                return wrathWidth(talent.unbridled_wrath.rank)
            end,
            crit = function()
                return mainhandWhiteRage(weapon.size, swingBase(1), mainhand_speed)
            end,
            -- The belief's rage from a hit on us (kind: "WOUND", "BLOCKED", "BLOCK", "DODGE", "PARRY", "MISS"): the
            -- expected gain and its half-width. Run in the belief's `now` context: `buff`, `talent` and `stat` read the belief
            -- at the hit; the helpers it calls get those values as arguments (their own environment is the file's).
            taken = function(kind, amount, attacker)
                local reduced = 1
                if buff.berserker_rage.up then
                    reduced = reduced / BERSERKER_RAGE_TAKEN -- divides the rage back up: x 2
                end
                local armorScale = 1
                for i = 1, #ARMOR_BUFFS do
                    if buff[ARMOR_BUFFS[i]].up then
                        armorScale = armorScale * ARMOR_BUFF_MULTIPLIER[i]
                    end
                end
                local _, armor = stat("UnitArmor")
                armor = armor * armorScale
                local gain, width = 0, 0
                -- -1 is the source's plain sentinel for hidden damage. The block kind still proves eligibility
                -- for Shield Specialization below; neither invent damage nor train its average from the sentinel.
                if (kind == "WOUND" or kind == "BLOCKED") and amount >= 0 then
                    local post = amount
                    if kind == "BLOCKED" then
                        post = post + stat("GetShieldBlock") -- the unblocked amount
                    end
                    gain = rageTaken(post, attacker, level, reduced, armor)
                    width = TAKEN_SPREAD * gain
                end
                local rank = talent.shield_specialization.rank
                if (kind == "BLOCK" or kind == "BLOCKED") and rank > 0 then
                    local g, w = proc(SHIELD_SPECIALIZATION_CHANCE * rank)
                    gain, width = gain + g, width + w
                end
                rank = talent.master_of_defense.rank
                if (kind == "DODGE" or kind == "PARRY") and rank > 0 and equipped.shield then
                    gain, width = proc(MASTER_OF_DEFENSE_CHANCE * rank)
                end
                return gain, width
            end,
        },

        offhand = {
            swing = "offhand",

            last = function()
                local swing = state.swings.offhand
                local t = state.query_time
                if state.offhand_speed == 0 then
                    return 0
                end
                return swing + floor((t - swing) / state.offhand_speed) * state.offhand_speed
            end,

            interval = "offhand_speed",

            stop = function()
                return state.swings.offhand == 0
            end,
            value = function()
                local speed = swingBase(2)
                speed = speed > 0 and speed or offhand_speed
                return 1.73 * speed * (1 + 0.1 * talent.dual_wield_specialization.rank)
                    + wrathRage(talent.unbridled_wrath.rank)
            end,
            width = function() -- Unbridled Wrath's roll, as the main hand's
                return wrathWidth(talent.unbridled_wrath.rank)
            end,
            -- A crit doubles the off hand's rage, Dual Wield Specialization included (W1, wowsims core/rage.go).
            crit = function()
                local speed = swingBase(2)
                return 1.73 * (speed > 0 and speed or offhand_speed) * (1 + 0.1 * talent.dual_wield_specialization.rank)
            end,
        },

        -- Reckless Swings' 5 rage a landed swing of either hand while charges last, for the sim's forecast only
        -- (`forecastOnly`: the belief pays it by the reaction; recklessRage above)
        reckless_mainhand = {
            swing = "mainhand",
            aura = "reckless_swings",
            forecastOnly = true,
            last = function()
                local swing = state.swings.mainhand
                if state.mainhand_speed == 0 then
                    return 0
                end
                return swing + floor((state.query_time - swing) / state.mainhand_speed) * state.mainhand_speed
            end,
            interval = "mainhand_speed",
            stop = function()
                return state.swings.mainhand == 0
            end,
            value = function(now)
                return recklessRage(1, now)
            end,
        },
        reckless_offhand = {
            swing = "offhand",
            aura = "reckless_swings",
            forecastOnly = true,
            last = function()
                local swing = state.swings.offhand
                if state.offhand_speed == 0 then
                    return 0
                end
                return swing + floor((state.query_time - swing) / state.offhand_speed) * state.offhand_speed
            end,
            interval = "offhand_speed",
            stop = function()
                return state.swings.offhand == 0
            end,
            value = function(now)
                return recklessRage(2, now)
            end,
        },

        -- Anger Management (12296): 1.5 rage every 5 s in combat (DB2 effect 0: aura 85, power regen 15 tenths of rage
        -- per 5 s; m2 = 1, m3 = 3 are only tooltip values), from the combat start, as wowsims/forever's log ticks it.
        anger_management = {
            talent = "anger_management",

            last = function()
                local start = state.combat
                if start == 0 then
                    return state.query_time
                end
                return start + floor((state.query_time - start) / 5) * 5
            end,

            interval = 5,

            stop = function()
                return state.combat == 0
            end,
            value = 1.5,
        },

        -- Bloodrage's aura (29131): 1 rage every second for 10 s (DB2 effect: periodic energize 10 every 1000 ms).
        -- Its ten ticks all land; the tenth, at the expiry, meets the decay's first quantum (the meta table below).
        bloodrage = {
            aura = "bloodrage",
            pausesDecay = true, -- no out-of-combat decay while it is up (in game, user-confirmed)

            last = function()
                local app = state.buff.bloodrage.applied
                return app + floor(state.query_time - app)
            end,

            interval = 1,
            -- Improved Bloodrage (12301): +25% a rank on each tick too (wowsims bloodrage.go:21-23)
            value = function()
                return 1 + 0.25 * talent.improved_bloodrage.rank
            end,
        },
    },
    nil,
    {
        -- Out-of-combat rage loss per second, the belief's `decay` (in the meta table: Hekili takes every regen entry for
        -- a model): the client's Rage tooltip, "1.25 Rage is lost every 1 sec" (measured 100 -> 0 in 82.2 s: 80 s plus
        -- reaction time); Anger Management's tooltip: 30% less.
        -- No `max`: rage is 100, and a Gnome's 105 comes from Expansive Mind in the Gnome's race pack
        -- (Hekili_Shared/Races/Gnome.lua, the belief's `maxMods`, event-facade spec §12b).
        decay = function()
            return 1.25 * (1 - 0.3 * talent.anger_management.rank)
        end,
        -- Stepped and front-loaded (stepped-decay design): 1.25 lost at once at the start of each 1 s window, the first
        -- when the decay starts (combat end, a tick aura's expiry), so Bloodrage's last tick ends at 10 - 1.25.
        decayInterval = function()
            return 1
        end,
        -- The share of the rage an ability flagged `refundOnAvoid = true` gives back when dodged, parried or missed:
        -- wowsims/forever's MissRefund (spelldata/attributes.go), 0.8 where the DB2 flags Discount Power On Miss and
        -- the spell issues the refund (the log's "Gained 12.000 rage from {OtherID: 8}" after a dodged 15-rage Sunder
        -- Armor); unmeasured in game. Not Cleave, Whirlwind, Thunder Clap, Victory Rush, Intercept or Charge.
        refundOnAvoid = 0.8,
    }
)

-- Talents: { talent tree (1 Arms, 2 Fury, 3 Protection: the dominant tree picks the spec), the definition spell,
-- max rank }: the 53 nodes of Forever's one talent tree (Raging Blows became Improved Whirlwind and Reckless Swings is
-- new at 4b0030a44b), grouped by their columns as the pane shows them. The tree is
-- wowsims/forever's ui/sim/talents/trees/warrior.json (tools/wowsims/talents.lua writes it; tests/Forever/
-- talent_trees_spec.lua checks it and the spec detection over it). Keys are Classic's where the talent exists (Bastion keeps Classic's
-- one_handed_weapon_specialization), snake_case names for the Forever-only ones. Each node reported one definition
-- spell at every rank the export saw (owned nodes at ranks 1-5 report their rank 1 spell; Iron Will and Defiance
-- define themselves by a higher DB2 rank's ID), so there are no rank aliases. The belief maps the trait walk's
-- spells to them.
spec:RegisterTalents({
    -- Arms (tree 1)
    improved_heroic_strike = { 1, 12282, 3 },
    deflection = { 1, 16462, 5 },
    improved_rend = { 1, 12286, 3 },
    improved_charge = { 1, 12285, 2 },
    improved_tactical_mastery = { 1, 12295, 3 }, -- 5 ranks before 4b0030a44b (e430b5e640)
    improved_overpower = { 1, 12290, 2 },
    anger_management = { 1, 12296, 1 },
    deep_wounds = { 1, 12834, 3 },
    spearing_strike = { 1, 1310222, 1 },
    two_handed_weapon_specialization = { 1, 12163, 3 },
    impale = { 1, 16493, 2 },
    bloodthrill = { 1, 1289682, 2 }, -- 5 ranks before 4b0030a44b (e430b5e640)
    sweeping_strikes = { 1, 12292, 1 },
    weaponmaster = { 1, 1290261, 5 },
    improved_slam = { 1, 12862, 2 }, -- the DB2 tab is Fury
    improved_hamstring = { 1, 12289, 3 },
    mortal_strike = { 1, 12294, 1 },
    -- Fury (tree 2)
    booming_voice = { 2, 12321, 5 },
    cruelty = { 2, 12320, 5 },
    lingering_rage = { 2, 1323964, 5 },
    unbridled_wrath = { 2, 12322, 5 },
    furious_precision = { 2, 1323963, 3 },
    piercing_howl = { 2, 12323, 1 },
    blood_craze = { 2, 16487, 3 },
    enrage = { 2, 12317, 5 },
    dual_wield_specialization = { 2, 23584, 5 },
    reckless_swings = { 2, 1329555, 1 },
    improved_execute = { 2, 20502, 2 },
    improved_berserker_rage = { 2, 20500, 2 },
    death_wish = { 2, 12328, 1 },
    gore_drinker = { 2, 1323967, 2 },
    improved_intercept = { 2, 20504, 2 },
    improved_whirlwind = { 2, 1310315, 2 },
    flurry = { 2, 12319, 3 }, -- 5 ranks before 4b0030a44b (e430b5e640)
    bloodthirst = { 2, 23881, 1 },
    -- Protection (tree 3)
    improved_bloodrage = { 3, 12301, 2 },
    shield_specialization = { 3, 12298, 5 },
    iron_will = { 3, 12962, 5 },
    anticipation = { 3, 12297, 5 },
    improved_revenge = { 3, 12797, 3 },
    improved_thunder_clap = { 3, 12287, 3 }, -- the DB2 tab is Arms
    last_stand = { 3, 12975, 1 },
    master_of_defense = { 3, 1310316, 2 },
    improved_disarm = { 3, 12313, 3 },
    defiance = { 3, 12792, 3 },
    improved_sunder_armor = { 3, 12308, 3 },
    vanguard = { 3, 1310317, 1 },
    improved_shield_bash = { 3, 12311, 2 },
    improved_shield_wall = { 3, 12312, 2 },
    concussion_blow = { 3, 12809, 1 },
    focused_rage = { 3, 29787, 3 },
    one_handed_weapon_specialization = { 3, 16538, 5 }, -- "Bastion" on Forever
    shield_slam = { 3, 23922, 1 },
})

spec:RegisterAuras({
    -- Simulation-only marker. Attack changes the real client's autoattack flag, not an aura; this marker keeps
    -- one forecast from recommending Attack repeatedly while the live flag has not changed yet.
    warrior_autoattacking = { duration = 3600, max_stack = 1 },
    battle_shout = {
        id = 6673,
        copy = rest(BATTLE_SHOUT),
        duration = 180,
        max_stack = 1,
    },
    battle_stance = {
        id = 2457,
        duration = 3600,
        max_stack = 1,
    },
    berserker_rage = {
        id = 18499,
        duration = 10,
        max_stack = 1,
    },
    berserker_stance = {
        id = 2458,
        duration = 3600,
        max_stack = 1,
    },
    blood_craze = {
        id = 16488,
        copy = { 16490, 16491 },
        duration = 6,
        tick_time = 1,
        max_stack = 1,
        reapplies = true, -- L451: wowsims ab0f00e4fc talents_fury.go registerBloodCraze: a crit or big hit taken
    },
    bloodrage = {
        id = 29131,
        copy = { 2687 }, -- the viewer's Bloodrage entry names the cast, links the buff
        duration = 10,
        tick_time = 1,
        max_stack = 1,
    },
    challenging_shout = {
        id = 1161,
        duration = 6,
        max_stack = 1,
    },
    charge_stun = {
        id = 7922,
        duration = 1,
        max_stack = 1,
    },
    -- Cleave or Heroic Strike queued on the next swing (C_Spell.IsCurrentSpell, applied in reset_precast). A full
    -- swing long, not the time to the swing, so it can outlast the real queue by up to one swing after a reset.
    cleave = {
        duration = function()
            return state.mainhand_speed
        end,
        max_stack = 1,
    },
    concussion_blow = {
        id = 12809,
        copy = { 1324556 }, -- the CDM item's spell
        duration = 5,
        max_stack = 1,
        debuffRetryDelay = 30, -- A refused stun can be temporary; never blacklist this target for the session.
    },
    death_wish = {
        id = 12328,
        duration = 30,
        max_stack = 1,
    },
    deep_wound = {
        id = 23255,
        copy = { 23256, 412609 }, -- 412609: the CDM item's spell
        duration = 12,
        max_stack = 1,
        reapplies = true, -- L451: wowsims ab0f00e4fc talents_arms.go registerDeepWounds: any physical crit
    },
    defensive_stance = {
        id = 71,
        duration = 3600,
        max_stack = 1,
    },
    demoralizing_shout = {
        id = 1160,
        copy = rest(DEMORALIZING_SHOUT),
        duration = 45,
        max_stack = 1,
    },
    disarm = {
        id = 676,
        copy = { 1324558 }, -- the CDM item's spell
        duration = 10,
        max_stack = 1,
    },
    enrage = {
        id = 12880,
        copy = { 14201, 14202, 14203, 14204 },
        duration = 12,
        max_stack = 1,
        reapplies = true, -- L451: wowsims ab0f00e4fc talents_fury.go registerEnrage: a roll on damage taken
    },
    -- A rogue's armor debuff; the Sunder Armor condition skips a target that has it.
    expose_armor = {
        id = 8647,
        copy = { 8649, 8650, 11197, 11198 },
        duration = 30,
        max_stack = 1,
    },
    flurry = {
        id = 12966,
        copy = { 12967, 12968, 12969, 12970 },
        duration = 15,
        max_stack = 3,
        reapplies = true, -- L451: wowsims ab0f00e4fc talents_fury.go registerFlurry: any melee crit
    },
    -- Gore Drinker's heal buff (the talent's trigger): 3 charges, 8 s, from the five abilities the tooltip names.
    gore_drinker = {
        id = 1323969,
        duration = 8,
        max_stack = 3,
    },
    hamstring = {
        id = 1715,
        copy = rest(HAMSTRING),
        debuffRetryDelay = 15, -- Wait one slow duration after a matched immunity on this target.
        duration = 15,
        max_stack = 1,
    },
    heroic_strike = {
        duration = function()
            return state.mainhand_speed
        end,
        max_stack = 1,
    },
    improved_hamstring = {
        id = 23694,
        duration = 5,
        max_stack = 1,
        reapplies = true, -- L451: wowsims ab0f00e4fc talents_arms.go registerImprovedHamstring: a roll on Hamstring
    },
    -- a priest's armor buff on us (rage from damage taken: ARMOR_BUFFS); the one Forever ID (DB2), 15 s
    inspiration = {
        id = 14893,
        duration = 15,
        max_stack = 1,
    },
    intercept_stun = {
        id = 20253,
        copy = { 20614, 20615 },
        duration = 3,
        max_stack = 1,
    },
    intimidating_shout = {
        id = 20511,
        copy = { 5246 },
        duration = 8,
        max_stack = 1,
    },
    last_stand = {
        id = 12976,
        copy = { 12975 }, -- as Bloodrage: the viewer entry names the cast, links the buff
        duration = 20,
        max_stack = 1,
    },
    mocking_blow = {
        id = 694,
        copy = rest(MOCKING_BLOW),
        duration = 6,
        max_stack = 1,
    },
    mortal_strike = {
        id = 12294,
        copy = rest(MORTAL_STRIKE),
        duration = 10,
        max_stack = 1,
    },
    -- Forever's Overpower window: a 5 s player aura (DB2 1282733, "Overpower"), unseen in combat (checkpoint Q6: the
    -- aura walk raises). Modelled as Classic did, from the dodge in the combat log (reset_precast).
    overpower_ready = {
        reapplies = true, -- L451: it comes back on its own
        id = 1282733,
        duration = 5,
        max_stack = 1,
    },
    -- Bloodthrill's own aura (1289681), the buff the CDM links; its proc opens the overpower_ready window above, which
    -- the plain usability read observes. Declared for the CDM mapping only: never applied. The 5 s is unsourced:
    -- it matches the Overpower window 1282733 (1289681 is not in the pin's spell data).
    bloodthrill = {
        reapplies = true, -- L451: it comes back on its own
        id = 1289681,
        duration = 5,
        max_stack = 1,
    },
    piercing_howl = {
        id = 12323,
        duration = 6,
        max_stack = 1,
    },
    reckless_swings = {
        id = 1329555,
        duration = 8,
        max_stack = 4,
    },
    recklessness = {
        id = 1719,
        duration = 15,
        max_stack = 1,
    },
    rend = {
        id = 772,
        debuffMechanic = "bleed",
        debuffImmuneNPCs = { 114 }, -- Harvest Watcher, verified in WoW Forever.
        copy = rest(REND),
        duration = function()
            return REND_DURATION[knownRank(REND)] or 9
        end,
        tick_time = 3,
        max_stack = 1,
    },
    retaliation = {
        id = 20230,
        duration = 15,
        max_stack = 30,
    },
    -- Revenge's window from the block, dodge or parry on us in the combat log, while Revenge is usable (reset_precast).
    revenge_usable = {
        reapplies = true, -- L451: it comes back on its own
        id = 5302, -- Defensive State, wowsims G/revenge.go:19-26: the same 5 s window
        duration = 5,
        max_stack = 1,
    },
    -- Victory Rush's window: 20 s from a kill that yields XP or honor (DB2 402974's PROC_FLAG_KILL triggers 402975).
    -- Timed from the plain usability flip (reset_precast), as the aura walk is secret in combat.
    victorious = {
        reapplies = true, -- L451: it comes back on its own
        id = 402975,
        duration = 20,
        max_stack = 1,
    },
    shield_bash_silenced = {
        id = 18498,
        copy = { 1324551 }, -- the CDM item's spell (Improved Shield Bash, "Silenced")
        duration = 3,
        max_stack = 1,
    },
    -- Shield Block's blocks are the aura's charges (DB2: SpellAuraOptions.ProcCharges = 2, no charge category): its
    -- stacks, each block or partial block on us spending one (the belief's `consumedBy`).
    shield_block = {
        id = 2565,
        duration = 7,
        max_stack = 2,
        consumedBy = { BLOCK = true, BLOCKED = true },
    },
    shield_wall = {
        id = 871,
        duration = 12,
        max_stack = 1,
    },
    sunder_armor = {
        id = 7386,
        copy = rest(SUNDER_ARMOR),
        duration = 30,
        max_stack = 5,
    },
    sweeping_strikes = {
        id = 12292,
        duration = 20,
        max_stack = 5,
    },
    taunt = {
        id = 355,
        duration = 3,
        max_stack = 1,
    },
    thunder_clap = {
        id = 6343,
        copy = rest(THUNDER_CLAP),
        duration = function()
            return THUNDER_CLAP_DURATION[knownRank(THUNDER_CLAP)] or 10
        end,
        max_stack = 1,
        shared = "target", -- any warrior's Thunder Clap slows the target (read from the target since GAP AJ)
    },
    -- A shaman's Windfury Totem raid aura on us (its three ranks). Its proc is a weapon strike (10610, wowsims
    -- core/buffs/drivers.go): main-hand weapon damage on the special's table, no extra swing and no swing reset; a landed
    -- strike pays rage as a main-hand swing does (rage.go:155, SpellFlagSwingRage). The belief does not pay that rage:
    -- the strike is a target row, secret live (shortcut: upgrade if a strike row turns plain).
    windfury = {
        id = 8515,
        copy = { 10609, 10612 },
        duration = 300,
        max_stack = 1,
    },
    -- Weaponmaster's three branches (talent 1290261; wowsims talents_arms.go:276-384 registers one aura each, tags 1/2/3 of
    -- the one spell id, so ours are id-less): up while the talent is known and either hand holds the branch's weapon kind
    -- (the gear scan's main_hand.sword and kin), applied at reset_precast. Display and custom priorities only; the sim-only
    -- auras are not tracked by the belief. Axe/polearm crit and mace/staff armor ignore are damage-only effects no
    -- priority consumes. The sword branch's extra attack (a chance roll on a landed melee hit, Whirlwind/Cleave once a
    -- cast, none from Sweeping Strikes; Windfury Totem's strike rolls it as a white swing does) stays unmodelled: the roll
    -- is unseen, and an observed
    -- extra swing already pays its rage through the swing rows. Needs in-game check: whether PLAYER_SWING fires for it.
    weaponmaster_axe_polearm = { duration = 3600, max_stack = 1 },
    weaponmaster_mace_staff = { duration = 3600, max_stack = 1 },
    weaponmaster_sword = { duration = 3600, max_stack = 1 },
})

-- A stance change drops all rage above the amount kept by Tactical Mastery and its improved talent.
spec:RegisterStateFunction("swap_stance", function(stance)
    removeBuff("battle_stance")
    removeBuff("defensive_stance")
    removeBuff("berserker_stance")

    capResource("rage", stanceKeep(talent.improved_tactical_mastery.rank))

    applyBuff(stance)
end)

-- Focused Rage: -1 rage a rank on the abilities its effect's class mask names (DB2 29787's SpellEffect
-- EffectSpellClassMask against each ability's SpellClassOptions: every strike, Disarm, Death Wish and the shouts
-- but Battle Shout), floored at 0. The DB2 holds one value (-30, rank 3's); the per-rank step is wowsims/forever's
-- logged costs at rank 3 (Shield Slam 17, Revenge 2, Sunder Armor 12: tests/Forever/wowsims/warrior_protection.log).
-- A file-local reading the caller's `talent`: the belief prices a cast in Families/Now.lua's context, which has
-- `talent` but no state functions.
local function offensive_cost(talent, cost)
    return max(0, cost - talent.focused_rage.rank)
end

-- Booming Voice: -5% a rank on the four shouts and, since 4b0030a44b, Piercing Howl (DB2 12321 effect 1, -25% at rank 5, class mask 983040; Battle Shout
-- 9 at rank 2 in wowsims/forever's Fury log), applied after the flat modifiers as the client's spell mods are;
-- `focused`: the shout is in Focused Rage's mask too.
local function shout_cost(talent, cost, focused)
    if focused then
        cost = offensive_cost(talent, cost)
    end
    return cost * (1 - 0.05 * talent.booming_voice.rank)
end

-- Improved Execute's -3 / -5 (DB2 20502: -50, rank 2's); rank 1's -3 is the rank curve wowsims/forever's spell data
-- generates from the DB2 (its log charges it), not wowsims's own logic.
local IMPROVED_EXECUTE = { [0] = 0, 3, 5 }

-- The reactive spans (L138): belief windows (Families/Windows.lua), so the forecast sees them (the sim's window copy)
-- and nothing of them lives here. The client's usability flip is the truth where it can answer (the engine's rule,
-- Spec.lua RegisterReaction); the outcome reactions time the span from its row (the row's own time: a held avoid's row
-- arrives late, R46) and open what the flip cannot show. `reopen`: a flip still true past the span (a second avoid,
-- kill or proc the client counts) opens it again, unless our cast spent it. These functions run in the belief's `now`
-- context.

-- Overpower's window (1282733, 5 s from our dodged swing or strike; Bloodthrill's proc opens it too). The client answers
-- only in Battle Stance: its plain no there is the truth; its short-of-rage answer tells nothing (the window's second
-- cost row, see usableNow). Out of the stance the dodge reaction alone opens it, as Fury's weave needs. A target change
-- ends it (its dodge was on that target, as Classic's origin/classic:Classic/Warrior.lua:400-456).
local function overpowerSeen()
    local r = knownRank(OVERPOWER)
    if r == 0 then
        return false
    end
    local usable, short = IsSpellUsable(OVERPOWER[r])
    if clientInBattle() and usable == true then
        return true
    elseif clientInBattle() and short ~= true then
        return false
    end
    return window.overpower.up -- no answer: the window holds as it is
end
spec:RegisterWindow("overpower", {
    evaluator = overpowerSeen,
    duration = 5,
    close_on_false = true,
    reopen = true,
    reset_on_target_change = true,
})
-- A dodge row can be another player's credited to our cast: in Battle Stance the client's plain no refuses it.
spec:RegisterReaction("overpower_dodge", {
    who = "target",
    outcome = "dodge",
    now = function()
        local r = knownRank(OVERPOWER)
        if r == 0 then
            return
        end
        local usable, short = IsSpellUsable(OVERPOWER[r])
        if not clientInBattle() or usable == true or short == true then
            closeWindow("overpower") -- the newest dodge restarts it, from its row
            openWindow("overpower")
        end
    end,
})

-- Revenge's window (Defensive State 5302, 5 s from a dodge, parry or block on us; a partly blocked swing too, as in game
-- and in wowsims, sim/warrior/revenge.go:31: the reaction's `block` covers BLOCKED): usable, or short only of rage.
local function revengeSeen()
    return reactive(REVENGE)
end
spec:RegisterWindow("revenge", { evaluator = revengeSeen, duration = 5, close_on_false = true, reopen = true })
local function revengeAvoid()
    if reactive(REVENGE) then
        closeWindow("revenge") -- the newest avoid restarts it, from its row
        openWindow("revenge")
    end
end
for _, outcome in ipairs({ "dodge", "parry", "block" }) do
    spec:RegisterReaction("revenge_" .. outcome, { who = "player", outcome = outcome, now = revengeAvoid })
end

local rend_ids, sunder_ids = {}, {}
for _, id in ipairs(REND) do
    rend_ids[id] = true
end
for _, id in ipairs(SUNDER_ARMOR) do
    sunder_ids[id] = true
end

-- Incoming swings still inform the fork's short-pull threat and rage reserve.
spec:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED", function()
    local _, subtype, _, _, _, _, _, destGUID = CombatLogGetCurrentEventInfo()
    if destGUID == state.GUID and (subtype == "SWING_DAMAGE" or subtype == "SWING_MISSED") then
        lastIncomingSwing = GetTime()
    end
end)

-- Victory Rush's window (Victorious 402975, 20 s from a kill that yields XP or honor): IsSpellUsable ignores the
-- cooldown, so its flip is the kill. It outlasts combat (mob to mob): `reopen` opens it again after combat end.
local function victorySeen()
    return reactive(VICTORY_RUSH)
end
spec:RegisterWindow("victory_rush", { evaluator = victorySeen, duration = 20, close_on_false = true, reopen = true })

local queuedSwing
spec:RegisterHook("reset_precast", function()
    if plain(IsCurrentSpell(6603)) == true then
        applyBuff("warrior_autoattacking")
    elseif buff.warrior_autoattacking.up then
        removeBuff("warrior_autoattacking")
    end
    -- The stance comes from the belief's Forms source (Game/State/Sources/Forms.lua) through the aura walk.
    local hs, cl = knownRank(HEROIC_STRIKE), knownRank(CLEAVE)
    queuedSwing = nil
    if hs > 0 and plain(IsCurrentSpell(HEROIC_STRIKE[hs])) == true then
        queuedSwing = "heroic_strike"
        applyBuff("heroic_strike")
    end
    if cl > 0 and plain(IsCurrentSpell(CLEAVE[cl])) == true then
        queuedSwing = "cleave"
        applyBuff("cleave")
    end

    if talent.weaponmaster.rank > 0 then
        local mh, oh = main_hand, off_hand
        if mh.axe or mh.polearm or oh.axe or oh.polearm then
            applyBuff("weaponmaster_axe_polearm")
        end
        if mh.mace or mh.staff or oh.mace or oh.staff then
            applyBuff("weaponmaster_mace_staff")
        end
        if mh.sword or oh.sword then
            applyBuff("weaponmaster_sword")
        end
    end

    -- The windows above as the auras the priorities and the Cooldown Manager name (the translator maps 1282733, 5302 /
    -- 25288 and 402975 to them), with the belief's expiry: the forecast refuses past it.
    -- shortcut: mirrored, not read as window.<name>; upgrade when the Warrior re-pin regenerates its priorities (RP-WAR)
    if now == query_time then
        -- in Battle Stance the client's short answer withholds it (the span holds): the belief's rage floor can sit
        -- over the truth, and the client's yes is the cost check base had (Arms loop: 19 presses short of rage)
        if window.overpower.up and not (clientInBattle() and not usableNow(OVERPOWER)) then
            applyBuff("overpower_ready", window.overpower.remains)
        end
        if window.revenge.up then
            applyBuff("revenge_usable", window.revenge.remains)
        end
        if window.victory_rush.up then
            applyBuff("victorious", window.victory_rush.remains)
        end
    end
end)

-- `timeToReady` of the three stances: they share a 1 s category cooldown.
local function stanceReady()
    return max(cooldown.battle_stance.remains, cooldown.defensive_stance.remains, cooldown.berserker_stance.remains)
end

local function interruptReadyTime()
    local casting = state.debuff.casting
    if casting.up and casting.v2 == 0 then
        -- The hostile cast end is modeled. Use the next real GCD for a current interrupt opportunity.
        if state.prot_contextual or state.warrior_pvp_interrupt or state.spec.fury and state.warrior_field then
            return state.cooldown.global_cooldown.remains
        elseif state.spec.arms and (state.level < 60 or state.arms_open_world) then
            return 0
        end
    end
    return state.timeToInterrupt()
end

-- A confirmed landed white swing pays 5 rage only if it can consume a charge of that application.
-- The resource model keeps the later exact balance when the swing report arrives after a read.
spec:RegisterReaction("reckless_swings", {
    who = "target",
    outcome = "land",
    confirmed = true,
    now = function()
        if removeStack("reckless_swings") then
            gain(5, "rage")
        end
    end,
})

-- A landed Heroic Strike or Cleave (wowsims talents_fury.go:65-87 and :374-420 at ab0f00e4fc; EV-0148, EV-0138): it
-- rolls Unbridled Wrath (its expected rage; the floor gains none, as no proc is seen). Paid at the cast, which
-- comes with its swing (onNextSwing): an `onLand` would idle on live (target rows secret). Its own avoid
-- (strikeAvoid) takes the estimate back. Reckless Swings is only booked on confirmed white hits. Its Flurry charge
-- (one a cast, landed or not) is not modelled: the belief reads the swings live.
-- shortcut: one Unbridled Wrath roll a Cleave, as on one target (wowsims rolls each target it lands on: a second target
-- is a roll short, the low side); upgrade with the belief's enemy count if a pack line reads rage after a Cleave.
local strikeWrath = 0
local function strikeNow()
    strikeWrath = wrathRage(talent.unbridled_wrath.rank)
    if strikeWrath > 0 then
        gain(strikeWrath, "rage", wrathWidth(talent.unbridled_wrath.rank)) -- the floor none, the top a whole proc
    end
end
local function strikeAvoid()
    if strikeWrath > 0 then
        spend(strikeWrath, "rage")
    end
    strikeWrath = 0
end

spec:RegisterAbilities({
    recover_threat = {
        name = L["Recover Threat"],
        texture = Hekili.TargetSwapTexture,
        unlisted = true,
        targetSwap = true,
        targetSwapSafe = function()
            return recovery.safeLanding()
        end,
        gcd = "off",
        startsCombat = false,
        usable = function()
            return state.prot_recover_threat
        end,
    },
    auto_attack = {
        id = 6603,
        texture = 135274, -- INV_Sword_04: the same Attack artwork with every equipped weapon.
        cast = 0,
        cooldown = 0,
        gcd = "off",
        startsCombat = true,
        known = knows({ 6603 }),
        nobuff = "warrior_autoattacking",
        usable = function()
            return state.warrior_start_attack, "requires an eligible melee target with autoattack off"
        end,
        -- Only predict the result. The player starts autoattack with the real Attack action; no live command is run.
        handler = function()
            applyBuff("warrior_autoattacking")
        end,
    },
    battle_shout = {
        id = 6673,
        copy = rest(BATTLE_SHOUT),
        cast = 0,
        cooldown = 0,
        gcd = "spell",

        spend = function()
            return shout_cost(talent, 10)
        end,
        spendType = "rage",

        startsCombat = false,
        known = knows(BATTLE_SHOUT),

        now = function()
            applyBuff("battle_shout")
        end,

        handler = function()
            applyBuff("battle_shout")
        end,
    },

    battle_stance = {
        id = 2457,
        cast = 0,
        cooldown = 1,
        gcd = "off",

        startsCombat = false,
        known = knows({ 2457 }),
        nobuff = "battle_stance",
        timeToReady = stanceReady,

        -- what the cast did to the now-state, in the belief's context (spec §12a)
        now = function()
            removeBuff("defensive_stance")
            removeBuff("berserker_stance")
            capResource("rage", stanceKeep(talent.improved_tactical_mastery.rank))
            applyBuff("battle_stance")
        end,

        handler = function()
            swap_stance("battle_stance")
        end,
    },

    berserker_rage = {
        id = 18499,
        cast = 0,
        cooldown = 30,
        gcd = "spell",

        startsCombat = false,
        known = knows({ 18499 }),
        form = "berserker_stance",

        -- what the cast did to the now-state, in the belief's context (spec §12a)
        now = function()
            applyBuff("berserker_rage")
            if talent.gore_drinker.rank > 0 then
                applyBuff("gore_drinker", nil, 3)
            end
            if talent.improved_berserker_rage.enabled then
                gain(5 * talent.improved_berserker_rage.rank, "rage")
            end
        end,

        handler = function()
            applyBuff("berserker_rage")
            if talent.gore_drinker.rank > 0 then
                applyBuff("gore_drinker", nil, 3)
            end
            -- wowsims spell data curve {50, 100} tenths: 5 / 10 rage (the DB2's 100 on rank 1 is not it; wowsims wins)
            if talent.improved_berserker_rage.enabled then
                gain(5 * talent.improved_berserker_rage.rank, "rage")
            end
        end,
    },

    berserker_stance = {
        id = 2458,
        cast = 0,
        cooldown = 1,
        gcd = "off",
        interrupts = function()
            return state.fury_pummel_stance
        end,

        startsCombat = false,
        known = knows({ 2458 }),
        nobuff = "berserker_stance",
        timeToReady = stanceReady,

        -- what the cast did to the now-state, in the belief's context (spec §12a)
        now = function()
            removeBuff("battle_stance")
            removeBuff("defensive_stance")
            capResource("rage", stanceKeep(talent.improved_tactical_mastery.rank))
            applyBuff("berserker_stance")
        end,

        handler = function()
            swap_stance("berserker_stance")
        end,
    },

    -- 10 rage now (DB2: energize 100), then 10 over 10 s from its aura (the resource's bloodrage entry). Its health
    -- cost is not simulated: the player's health is secret on Forever.
    bloodrage = {
        id = 2687,
        cast = 0,
        cooldown = 60,
        gcd = "off",
        displayPlayerFloor = BLOODRAGE_HEALTH_FLOOR,

        startsCombat = false,
        known = knows({ 2687 }),

        -- what the cast did to the now-state, in the belief's context (spec §12a)
        now = function()
            gain(10 * (1 + 0.25 * talent.improved_bloodrage.rank), "rage")
            applyBuff("bloodrage")
            if talent.gore_drinker.rank > 0 then
                applyBuff("gore_drinker", nil, 3)
            end
        end,

        handler = function()
            -- 12301 (in-game tooltip): +25% of the rage Bloodrage generates a rank.
            gain(10 * (1 + 0.25 * talent.improved_bloodrage.rank), "rage")
            applyBuff("bloodrage")
            if talent.gore_drinker.rank > 0 then
                applyBuff("gore_drinker", nil, 3)
            end
        end,
    },

    bloodthirst = {
        id = 23881,
        copy = rest(BLOODTHIRST),
        cast = 0,
        cooldown = 6,
        gcd = "spell",

        spend = function()
            return offensive_cost(talent, 30)
        end,
        spendType = "rage",

        talent = "bloodthirst",
        startsCombat = true,
        refundOnAvoid = true, -- wowsims talents_fury.go; DB2 Discount Power On Miss
        known = knows(BLOODTHIRST),

        now = function()
            if talent.gore_drinker.rank > 0 then
                applyBuff("gore_drinker", nil, 3)
            end
        end,

        handler = function()
            if talent.gore_drinker.rank > 0 then
                applyBuff("gore_drinker", nil, 3)
            end
        end,
    },

    challenging_shout = {
        id = 1161,
        expects = "debuff", -- no damage (DB2, wowsims): its ticket takes its own avoid only
        cast = 0,
        cooldown = 600,
        gcd = "spell",

        spend = function()
            return shout_cost(talent, 5, true)
        end,
        spendType = "rage",

        startsCombat = true,
        known = knows({ 1161 }),
        toggle = "defensives",

        now = function()
            applyDebuff("target", "challenging_shout")
        end,

        handler = function()
            applyDebuff("target", "challenging_shout")
        end,
    },

    charge = {
        id = 100,
        copy = rest(CHARGE),
        -- no damage (DB2, wowsims charge.go): its ticket takes its own avoid only. The stun lands when the charge
        -- arrives, so its speed widens the verdict's window for it alone (cdm-facts fix round 1 I3).
        -- shortcut: 21 yd/s is Feral Charge's (one 863 ms sample, Druid.lua), borrowed, unmeasured; upgrade with a probe
        -- pairing distance with the stun's light
        expects = "debuff",
        velocity = 21,
        cast = 0,
        cooldown = 15,
        gcd = "off",

        startsCombat = true,
        known = knows(CHARGE),
        -- Vanguard: Charge also in Defensive Stance (Forever, 1310317)
        form = function()
            if talent.vanguard.enabled and buff.defensive_stance.up then
                return "defensive_stance"
            end
            return "battle_stance"
        end,

        -- The spell's own range check: exact, where target.minR/maxR are only the coarse bracket (VS.TargetRange).
        usable = function()
            return combat == 0 and not action.rend.in_range, "cannot be in combat; target must be outside melee range"
        end,

        -- what the cast did to the now-state, in the belief's context (spec §12a)
        now = function()
            gain(chargeRage() + 3 * talent.improved_charge.rank, "rage")
            applyDebuff("target", "charge_stun")
        end,

        handler = function()
            setDistance(7)
            if not target.is_boss then
                applyDebuff("target", "charge_stun")
            end
            gain(chargeRage() + 3 * talent.improved_charge.rank, "rage")
        end,
    },

    cleave = {
        id = 845,
        copy = rest(CLEAVE),
        cast = 0,
        cooldown = 0,
        gcd = "off",

        spend = function()
            return offensive_cost(talent, 20)
        end,
        spendType = "rage",

        startsCombat = true,
        onNextSwing = true, -- The belief: paid at the main hand's next swing, which then brings no rage
        known = knows(CLEAVE),
        now = strikeNow,
        onAvoid = strikeAvoid,

        usable = function()
            if weapon.size == 0 then
                return false, "requires a melee weapon"
            end
            return not buff.heroic_strike.up and not buff.cleave.up, "a strike is already queued"
        end,

        handler = function()
            applyBuff("cleave")
        end,
    },

    concussion_blow = {
        id = 12809,
        cast = 0,
        debuffApplication = "concussion_blow",
        cooldown = 45,
        gcd = "off",

        spend = function()
            return offensive_cost(talent, 10)
        end,
        spendType = "rage",

        talent = "concussion_blow",
        startsCombat = true,
        refundOnAvoid = true, -- wowsims talents_protection.go; DB2 Discount Power On Miss
        known = knows({ 12809 }),
        usable = hasMeleeWeapon,
        priorityInterruptRange = { 0, 5 },
        priorityInterruptStun = true,

        now = function()
            applyDebuff("target", "concussion_blow")
        end,

        handler = function()
            applyDebuff("target", "concussion_blow")
            interrupt()
        end,
    },

    death_wish = {
        id = 12328,
        cast = 0,
        cooldown = 180,
        gcd = "spell",

        spend = function()
            return offensive_cost(talent, 10)
        end,
        spendType = "rage",

        talent = "death_wish",
        startsCombat = true,
        known = knows({ 12328 }),
        toggle = "cooldowns",

        now = function()
            applyBuff("death_wish")
            if talent.gore_drinker.rank > 0 then
                applyBuff("gore_drinker", nil, 3)
            end
        end,

        handler = function()
            applyBuff("death_wish")
            if talent.gore_drinker.rank > 0 then
                applyBuff("gore_drinker", nil, 3)
            end
        end,
    },

    defensive_stance = {
        id = 71,
        cast = 0,
        cooldown = 1,
        gcd = "off",

        startsCombat = false,
        known = knows({ 71 }),
        nobuff = "defensive_stance",
        timeToReady = stanceReady,

        -- what the cast did to the now-state, in the belief's context (spec §12a)
        now = function()
            removeBuff("battle_stance")
            removeBuff("berserker_stance")
            capResource("rage", stanceKeep(talent.improved_tactical_mastery.rank))
            applyBuff("defensive_stance")
        end,

        handler = function()
            swap_stance("defensive_stance")
        end,
    },

    demoralizing_shout = {
        id = 1160,
        expects = "debuff", -- no damage (DB2, wowsims): its ticket takes its own avoid only
        areaDebuff = { aura = "demoralizing_shout", radius = 10, melee = REND },
        copy = rest(DEMORALIZING_SHOUT),
        cast = 0,
        cooldown = 0,
        gcd = "spell",

        spend = function()
            return shout_cost(talent, 10, true)
        end,
        spendType = "rage",

        startsCombat = true,
        known = knows(DEMORALIZING_SHOUT),

        -- what the cast did to the now-state, in the belief's context (spec §12a)
        now = function()
            applyDebuff("target", "demoralizing_shout")
        end,

        handler = function()
            applyDebuff("target", "demoralizing_shout")
            active_dot.demoralizing_shout = active_enemies
        end,
    },

    disarm = {
        id = 676,
        expects = "debuff", -- no damage (DB2, wowsims): its ticket takes its own avoid only
        missable = true,
        cast = 0,
        -- Improved Disarm (12313): -7 / -13 / -20 s (the pin's spell data curve)
        cooldown = function()
            return 60 - IMPROVED_DISARM[talent.improved_disarm.rank]
        end,
        gcd = "spell",

        spend = function()
            return offensive_cost(talent, 20)
        end,
        spendType = "rage",

        startsCombat = true,
        refundOnAvoid = true, -- wowsims disarm.go; DB2 Discount Power On Miss
        known = knows({ 676 }),
        toggle = "defensives",
        form = "defensive_stance",

        now = function()
            applyDebuff("target", "disarm")
        end,

        handler = function()
            applyDebuff("target", "disarm")
        end,
    },

    -- Usable below 20% health: the target's health is secret on Forever, so the window is the plain usability read.
    execute = {
        id = 5308,
        copy = rest(EXECUTE),
        cast = 0,
        cooldown = 0,
        gcd = "spell",

        spend = function()
            return offensive_cost(talent, 15 - IMPROVED_EXECUTE[talent.improved_execute.rank])
        end,
        spendType = "rage",

        startsCombat = true,
        -- An avoid costs the base rage alone, none of it back, and keeps the extra rage (wowsims execute.go at e4ef929e54,
        -- 7025f28b98: 36 avoided Executes in in-game logs), so no `refundOnAvoid`; the extra the `now` below spent
        -- comes back on the avoid (L1237).
        refundNowOnAvoid = true,
        known = knows(EXECUTE),
        nobuff = "defensive_stance",
        healthGate = 0.2, -- usable at or below 20% of the target's health: the belief's target health reads it

        usable = function()
            if weapon.size == 0 then
                return false, "requires a melee weapon"
            end
            return reactive(EXECUTE), "requires target health under 20 percent"
        end,

        -- the belief's side of the handler: the rest after the cost goes into the strike (wowsims execute.go; gaps.md
        -- "Execute floor": with the cost alone the floor stayed above the truth); the band's top, so est, lo and hi
        -- all reach 0 (each clamps there)
        now = function()
            spend(rage.hi, "rage")
        end,

        handler = function()
            spend(rage.lo, "rage") -- the rest of the rage goes into the strike (the sim's floor, border batch 2)
        end,
    },

    hamstring = {
        id = 1715,
        debuffApplication = "hamstring",
        copy = rest(HAMSTRING),
        cast = 0,
        cooldown = 0,
        gcd = "spell",

        spend = function()
            return offensive_cost(talent, 10)
        end,
        spendType = "rage",

        startsCombat = true,
        refundOnAvoid = true, -- wowsims hamstring.go; DB2 Discount Power On Miss
        known = knows(HAMSTRING),
        nobuff = "defensive_stance",
        usable = hasMeleeWeapon,

        -- what the cast did to the now-state, in the belief's context (spec §12a)
        now = function()
            applyDebuff("target", "hamstring")
        end,

        handler = function()
            applyDebuff("target", "hamstring")
        end,
    },

    heroic_strike = {
        id = 78,
        copy = rest(HEROIC_STRIKE),
        cast = 0,
        cooldown = 0,
        gcd = "off",

        -- Improved Heroic Strike: -1 a rank
        spend = function()
            return offensive_cost(talent, 15 - talent.improved_heroic_strike.rank)
        end,
        spendType = "rage",

        startsCombat = true,
        refundOnAvoid = true, -- wowsims heroic_strike_cleave.go; DB2 Discount Power On Miss
        -- The belief pays at the main hand's next swing. Forward simulation reserves the cost at the press
        -- and suppresses that swing's white Rage. Cleave uses the same queue behavior.
        onNextSwing = true,
        known = knows(HEROIC_STRIKE),
        now = strikeNow,
        onAvoid = strikeAvoid,

        usable = function()
            if weapon.size == 0 then
                return false, "requires a melee weapon"
            end
            return not buff.heroic_strike.up and not buff.cleave.up, "a strike is already queued"
        end,

        handler = function()
            applyBuff("heroic_strike")
        end,
    },

    intercept = {
        id = 20252,
        copy = rest(INTERCEPT),
        -- The stun lands when the charge arrives: Charge's velocity (cdm-facts fix round 1 I3). Its damage is the stun's
        -- (wowsims intercept.go), at the arrival; the ticket takes its avoid only, so the stun's own wound (a secret
        -- amount on live: background) or crit row (routed by kind) goes to nobody's ticket.
        expects = "debuff",
        velocity = 21,
        cast = 0,
        -- Improved Intercept (20504): -5 s a rank
        cooldown = function()
            return 30 - 5 * talent.improved_intercept.rank
        end,
        gcd = "off",

        spend = function()
            return offensive_cost(talent, 10)
        end,
        spendType = "rage",

        startsCombat = true,
        known = knows(INTERCEPT),
        form = "berserker_stance",

        -- The spell's own range check: exact, where target.minR/maxR are only the coarse bracket (VS.TargetRange).
        usable = function()
            return action.intercept.in_range, "target must be within Intercept's range"
        end,

        -- what the cast did to the now-state, in the belief's context (spec §12a)
        now = function()
            applyDebuff("target", "intercept_stun")
        end,

        handler = function()
            setDistance(7)
            applyDebuff("target", "intercept_stun")
        end,
    },

    intimidating_shout = {
        id = 5246,
        defensives = true,
        expects = "debuff", -- no damage (DB2, wowsims): its ticket takes its own avoid only
        cast = 0,
        cooldown = 180,
        gcd = "spell",

        spend = function()
            return shout_cost(talent, 25, true)
        end,
        spendType = "rage",

        startsCombat = true,
        known = knows({ 5246 }),

        now = function()
            applyDebuff("target", "intimidating_shout")
        end,

        handler = function()
            applyDebuff("target", "intimidating_shout")
        end,
    },

    -- Classic also raised the simulated maximum health; the player's health is secret on Forever.
    last_stand = {
        id = 12975,
        cast = 0,
        cooldown = 180,
        gcd = "off",

        talent = "last_stand",
        startsCombat = false,
        known = knows({ 12975 }),
        toggle = "defensives",

        now = function()
            applyBuff("last_stand")
        end,

        handler = function()
            applyBuff("last_stand")
        end,
    },

    mocking_blow = {
        id = 694,
        copy = rest(MOCKING_BLOW),
        cast = 0,
        cooldown = 120,
        gcd = "spell",

        spend = function()
            return offensive_cost(talent, 10)
        end,
        spendType = "rage",

        startsCombat = true,
        refundOnAvoid = true, -- wowsims mocking_blow.go; DB2 Discount Power On Miss
        known = knows(MOCKING_BLOW),
        form = "battle_stance",

        now = function()
            applyDebuff("target", "mocking_blow")
        end,

        handler = function()
            applyDebuff("target", "mocking_blow")
        end,
    },

    mortal_strike = {
        id = 12294,
        copy = rest(MORTAL_STRIKE),
        cast = 0,
        cooldown = 6,
        gcd = "spell",

        spend = function()
            return offensive_cost(talent, 30)
        end,
        spendType = "rage",

        talent = "mortal_strike",
        startsCombat = true,
        refundOnAvoid = true, -- wowsims talents_arms.go; DB2 Discount Power On Miss
        known = knows(MORTAL_STRIKE),
        usable = hasMeleeWeapon,

        now = function()
            applyDebuff("target", "mortal_strike")
        end,

        handler = function()
            applyDebuff("target", "mortal_strike")
        end,
    },

    overpower = {
        id = 7384,
        copy = rest(OVERPOWER),
        cast = 0,
        cooldown = 5,
        gcd = "spell",

        spend = function()
            return offensive_cost(talent, 5)
        end,
        spendType = "rage",

        startsCombat = true,
        refundOnAvoid = true, -- wowsims overpower.go; DB2 Discount Power On Miss
        known = knows(OVERPOWER),
        form = "battle_stance",
        -- (ruling 36) a strict sequence's default start test (no start_on_first) may pass it out of Battle Stance when
        -- the sequence's first member is the stance (Arms battle_stance_overpower)
        sequence_ignore = { "form" },

        usable = function()
            if weapon.size == 0 then
                return false, "requires a melee weapon"
            end
            return buff.overpower_ready.up, "only usable after dodging"
        end,

        now = function()
            closeWindow("overpower") -- the cast spends the window (L138)
        end,

        handler = function()
            removeBuff("overpower_ready")
        end,
    },

    piercing_howl = {
        id = 12323,
        cast = 0,
        defensives = true,
        debuffApplication = "piercing_howl",
        cooldown = 0,
        gcd = "spell",

        -- Focused Rage's class mask names it (29787, unchanged between the pins: the old kit missed it) and, since
        -- 4b0030a44b, Booming Voice's does too (12321's mask gained its bit)
        spend = function()
            return shout_cost(talent, 10, true)
        end,
        spendType = "rage",

        talent = "piercing_howl",
        startsCombat = true,
        known = knows({ 12323 }),

        -- what the cast did to the now-state, in the belief's context (spec §12a)
        now = function()
            applyDebuff("target", "piercing_howl")
        end,

        handler = function()
            applyDebuff("target", "piercing_howl")
        end,
    },

    pummel = {
        id = 6552,
        copy = rest(PUMMEL),
        cast = 0,
        cooldown = 10,
        gcd = "spell", -- the DB2's (start recovery 1500 ms); Classic had it off the GCD (checkpoint question)

        spend = function()
            return offensive_cost(talent, 10)
        end,
        spendType = "rage",

        startsCombat = true,
        refundOnAvoid = true, -- wowsims pummel.go; DB2 Discount Power On Miss
        known = knows(PUMMEL),
        toggle = "interrupts",
        form = "berserker_stance",
        debuff = "casting",
        priorityInterruptRange = { 0, 5 },
        readyTime = interruptReadyTime,

        handler = function()
            interrupt()
        end,
    },

    -- Fury talent (1329555, new at 4b0030a44b): 15 s cooldown, a 1 s GCD, 25% of base health (unsimulated, like
    -- Bloodrage's: the player's health is secret) for 4 charges in 8 s; each white swing spends one and gives 5 rage.
    -- The cast arms the charges. The landed-swing reaction and the forward swing forecast account for their rage.
    reckless_swings = {
        id = 1329555,
        cast = 0,
        cooldown = 15,
        gcd = "spell",
        gcdTime = 1,
        -- The guide requires health strictly above 30%. Use the client health curve's boundary precision.
        displayPlayerFloor = 30.0001,

        startsCombat = false,
        talent = "reckless_swings",
        known = knows({ 1329555 }),

        now = function()
            applyBuff("reckless_swings", nil, 4)
            if talent.gore_drinker.rank > 0 then
                applyBuff("gore_drinker", nil, 3)
            end
        end,

        handler = function()
            applyBuff("reckless_swings", nil, 4)
            if talent.gore_drinker.rank > 0 then
                applyBuff("gore_drinker", nil, 3)
            end
        end,
    },

    recklessness = {
        id = 1719,
        cast = 0,
        cooldown = 1800,
        gcd = "spell",

        startsCombat = false,
        known = knows({ 1719 }),
        toggle = "cooldowns",
        form = "berserker_stance",

        now = function()
            applyBuff("recklessness")
        end,

        handler = function()
            applyBuff("recklessness")
        end,
    },

    rend = {
        id = 772,
        debuffApplication = "rend",
        copy = rest(REND),
        cast = 0,
        cooldown = 0,
        gcd = "spell",

        spend = function()
            return offensive_cost(talent, 10)
        end,
        spendType = "rage",

        startsCombat = true,
        refundOnAvoid = true, -- wowsims rend.go; DB2 Discount Power On Miss
        known = knows(REND),
        nobuff = "berserker_stance",
        usable = hasMeleeWeapon,
        sequence_ignore = { "nobuff" }, -- (ruling 36) as Overpower's: Arms battle_stance_rend

        -- what the cast did to the now-state, in the belief's context (spec §12a)
        now = function()
            applyDebuff("target", "rend", REND_DURATION[knownRank(REND)] or 9)
        end,

        handler = function()
            applyDebuff("target", "rend")
        end,
    },

    retaliation = {
        id = 20230,
        cast = 0,
        cooldown = 900,
        gcd = "spell",

        startsCombat = false,
        known = knows({ 20230 }),
        toggle = "cooldowns",
        form = "battle_stance",

        now = function()
            applyBuff("retaliation", nil, 30)
        end,

        handler = function()
            applyBuff("retaliation", nil, 30)
        end,
    },

    revenge = {
        id = 6572,
        copy = rest(REVENGE),
        cast = 0,
        cooldown = 5,
        gcd = "spell",

        spend = function()
            return offensive_cost(talent, 5)
        end,
        spendType = "rage",

        startsCombat = true,
        refundOnAvoid = true, -- wowsims revenge.go; DB2 Discount Power On Miss
        known = knows(REVENGE),
        usable = hasMeleeWeapon,

        form = "defensive_stance",
        buff = "revenge_usable",

        handler = function()
            removeBuff("revenge_usable")
        end,
    },

    shield_bash = {
        id = 72,
        copy = rest(SHIELD_BASH),
        cast = 0,
        cooldown = 12,
        gcd = "spell", -- the DB2's (start recovery 1500 ms); Classic had it off the GCD (checkpoint question)

        spend = function()
            return offensive_cost(talent, 10)
        end,
        spendType = "rage",

        startsCombat = true,
        refundOnAvoid = true, -- wowsims shield_bash.go; DB2 Discount Power On Miss
        known = knows(SHIELD_BASH),
        toggle = "interrupts",
        form = function()
            return buff.battle_stance.up and "battle_stance" or "defensive_stance"
        end,
        equipped = "shield",
        debuff = "casting",
        priorityInterruptRange = { 0, 5 },
        readyTime = interruptReadyTime,

        now = function()
            if talent.improved_shield_bash.rank >= 1 then
                applyDebuff("target", "shield_bash_silenced")
            end
        end,

        handler = function()
            interrupt()
            if talent.improved_shield_bash.rank >= 1 then
                applyDebuff("target", "shield_bash_silenced")
            end
        end,
    },

    shield_block = {
        id = 2565,
        cast = 0,
        cooldown = 5,
        gcd = "off",

        spend = 10,
        spendType = "rage",

        startsCombat = false,
        known = knows({ 2565 }),
        form = "defensive_stance",
        equipped = "shield",

        now = function()
            applyBuff("shield_block", nil, 2)
        end,

        handler = function()
            applyBuff("shield_block", nil, 2)
        end,
    },

    shield_slam = {
        id = 23922,
        copy = rest(SHIELD_SLAM),
        cast = 0,
        cooldown = 6,
        gcd = "spell",

        spend = function()
            return offensive_cost(talent, 20)
        end,
        spendType = "rage",

        startsCombat = true,
        refundOnAvoid = true, -- wowsims talents_protection.go; DB2 Discount Power On Miss
        known = knows(SHIELD_SLAM),
        equipped = "shield",
    },

    shield_wall = {
        id = 871,
        cast = 0,
        -- Improved Shield Wall (12312): -330 s a rank (the pin's curve, 900 -> 570 / 240; the 240 is unmeasured in game)
        cooldown = function()
            return 900 - 330 * talent.improved_shield_wall.rank
        end,
        gcd = "spell", -- the DB2's (start recovery 1500 ms); Classic had it off the GCD (checkpoint question)

        startsCombat = false,
        known = knows({ 871 }),
        toggle = "defensives",
        form = "defensive_stance",
        equipped = "shield",

        now = function()
            applyBuff("shield_wall")
        end,

        handler = function()
            applyBuff("shield_wall")
        end,
    },

    -- Forever gave Slam a 15 s cooldown (wowsims/forever's category recovery from 4b0030a44b, 18 s before: hotfix 113600)
    -- and a rank 1 at level 20.
    slam = {
        id = 1240193,
        copy = rest(SLAM),
        -- Improved Slam (12862, wowsims/forever's curves at 4b0030a44b): the cast and the GCD 0.25 s a rank shorter (1 s
        -- at 2/2: wowsims's log) and the cooldown 2.5 s a rank (10 s at 2/2); at 2/2 Slam no longer delays the swing (its
        -- tooltip), and this kit models no delay either way
        cast = function()
            return 1.5 - 0.25 * talent.improved_slam.rank
        end,
        cooldown = function()
            return 15 - 2.5 * talent.improved_slam.rank
        end,
        gcd = "spell",
        gcdTime = function()
            return talent.improved_slam.enabled and 1.5 - 0.25 * talent.improved_slam.rank or nil
        end,

        spend = function()
            return offensive_cost(talent, 15)
        end,
        spendType = "rage",

        startsCombat = true,
        refundOnAvoid = true, -- wowsims slam.go; DB2 Discount Power On Miss
        known = knows(SLAM),
        usable = hasMeleeWeapon,
    },

    -- Forever: a strike with a 20 s cooldown, an Arms talent (node 1310222; the DB2's level 1 is not the gate).
    spearing_strike = {
        id = 1310222,
        cast = 0,
        cooldown = 20,
        gcd = "spell",

        spend = function()
            return offensive_cost(talent, 15)
        end,
        spendType = "rage",

        startsCombat = true,
        refundOnAvoid = true, -- wowsims talents_arms.go; DB2 Discount Power On Miss
        talent = "spearing_strike",
        known = knows({ 1310222 }),
        usable = hasMeleeWeapon,
        form = "battle_stance",
    },

    sunder_armor = {
        id = 7386,
        expects = "debuff", -- no damage (DB2, wowsims): its ticket takes its own avoid only
        copy = rest(SUNDER_ARMOR),
        cast = 0,
        cooldown = 0,
        gcd = "spell",

        spend = function()
            return offensive_cost(talent, 15 - talent.improved_sunder_armor.rank)
        end,
        spendType = "rage",

        startsCombat = true,
        refundOnAvoid = true, -- wowsims sunder_armor.go; DB2 Discount Power On Miss
        known = knows(SUNDER_ARMOR),
        usable = hasMeleeWeapon,

        -- what the cast did to the now-state, in the belief's context (spec §12a)
        now = function()
            applyDebuff("target", "sunder_armor", nil, min(5, debuff.sunder_armor.stack + 1))
        end,

        handler = function()
            applyDebuff("target", "sunder_armor", nil, min(5, debuff.sunder_armor.stack + 1))
        end,
    },

    sweeping_strikes = {
        id = 12292,
        cast = 0,
        cooldown = 30,
        gcd = "off",

        spend = 30,
        spendType = "rage",

        talent = "sweeping_strikes",
        startsCombat = false,
        known = knows({ 12292 }),
        form = "battle_stance",
        toggle = "cooldowns",

        now = function()
            applyBuff("sweeping_strikes", nil, 5)
        end,

        handler = function()
            applyBuff("sweeping_strikes", nil, 5)
        end,
    },

    taunt = {
        id = 355,
        expects = "debuff", -- no damage (DB2, wowsims): its ticket takes its own avoid only
        cast = 0,
        cooldown = 8,
        gcd = "off",

        startsCombat = true,
        known = knows({ 355 }),
        form = "defensive_stance",

        now = function()
            applyDebuff("target", "taunt")
        end,

        handler = function()
            applyDebuff("target", "taunt")
        end,
    },

    thunder_clap = {
        id = 6343,
        copy = rest(THUNDER_CLAP),
        cast = 0,
        cooldown = 6,
        gcd = "spell",

        spend = function()
            return offensive_cost(talent, 20 - 2 * talent.improved_thunder_clap.rank)
        end,
        spendType = "rage",

        startsCombat = true,
        known = knows(THUNDER_CLAP),
        nobuff = "berserker_stance",

        -- what the cast did to the now-state, in the belief's context (spec §12a)
        now = function()
            applyDebuff("target", "thunder_clap", THUNDER_CLAP_DURATION[knownRank(THUNDER_CLAP)] or 10)
        end,

        handler = function()
            applyDebuff("target", "thunder_clap")
            active_dot.thunder_clap = min(active_enemies, 4 + active_dot.thunder_clap)
        end,
    },

    -- Forever: usable within Victorious (20 s) after a kill that yields experience or honor; free, 30 s cooldown (DB2 402927).
    victory_rush = {
        id = 402927,
        cast = 0,
        cooldown = 30,
        gcd = "spell",

        startsCombat = true,
        known = knows(VICTORY_RUSH),

        usable = function()
            return buff.victorious.up, "only usable after a kill"
        end,

        -- what the cast did to the now-state, in the belief's context (spec §12a): the cast spends the window (L138)
        now = function()
            closeWindow("victory_rush")
        end,

        handler = function()
            removeBuff("victorious") -- confirmed in game (user, 2026-10-18)
        end,
    },

    whirlwind = {
        id = 1680,
        cast = 0,
        -- Improved Whirlwind (1310315): -1 s a rank (wowsims/forever's curve {-1000, -2000}, misc 11)
        cooldown = function()
            return 10 - talent.improved_whirlwind.rank
        end,
        gcd = "spell",

        spend = function()
            return offensive_cost(talent, WHIRLWIND_RAGE_COST)
        end,
        spendType = "rage",

        startsCombat = true,
        known = knows(WHIRLWIND),
        usable = hasMeleeWeapon,
        form = "berserker_stance",
    },
})

-- The rage a stance swap would leave (swap_stance's rule: the rage now, up to what is kept), for a priority's guard:
-- Tactical Mastery is a passive, which no priority can read (Fury's overpower_weaving guard, the user's ruling
-- 2026-10-21).
spec:RegisterStateExpr("stance_rage_limit", function()
    return stanceKeep(talent.improved_tactical_mastery.rank)
end)

spec:RegisterStateExpr("stance_rage_kept", function()
    return min(rage.lo, stanceKeep(talent.improved_tactical_mastery.rank))
end)

-- Arms field play leaves a deliberately equipped tank setup in its chosen stance.
spec:RegisterStateExpr("arms_shield_stance", function()
    return action.defensive_stance.known and buff.defensive_stance.up and equipped.shield
end)

-- A four-target Whirlwind can justify losing up to a base Slam's 15 Rage. Check retained Rage
-- before swapping. A Warrior already in Berserker can use all available Rage for Whirlwind.
spec:RegisterStateExpr("arms_whirlwind_ready", function()
    if
        not action.whirlwind.known
        or action.whirlwind.disabled
        or not action.berserker_stance.known
        or not cooldown.whirlwind.ready
        or weapon.size == 0
        or state.warrior_nearby_enemies < 4
    then
        return false
    end
    if buff.berserker_stance.up then
        return rage.lo >= action.whirlwind.cost
    end
    return not action.berserker_stance.disabled
        and not state.arms_shield_stance
        and state.stance_rage_kept >= action.whirlwind.cost
        and rage.hi <= state.stance_rage_limit + 15
end)

spec:RegisterStateExpr("arms_resume_battle", function()
    return action.berserker_stance.known
        and buff.berserker_stance.up
        and rage.hi <= state.stance_rage_limit + 15
        and not state.arms_whirlwind_ready
end)

-- Berserker Rage can be learned before Whirlwind. Use the base cost until that spender is trained.
spec:RegisterStateExpr("fury_whirlwind_cost", function()
    return action.whirlwind.known and action.whirlwind.cost or WHIRLWIND_RAGE_COST
end)

-- Fury can keep its early Battle Stance attacks if the Berserker quest is incomplete, or if
-- Whirlwind or its stance is disabled. Already being in that stance still grants access.
spec:RegisterStateExpr("fury_whirlwind_available", function()
    return action.whirlwind.known
        and not action.whirlwind.disabled
        and action.berserker_stance.known
        and (buff.berserker_stance.up or not action.berserker_stance.disabled)
end)

-- Prepare Whirlwind for an engaged pack while Rage is low. On a single, change stance
-- for the attack only when the retained Rage can already pay for it.
spec:RegisterStateExpr("fury_whirlwind_stance", function()
    return buff.battle_stance.up
        and state.fury_whirlwind_available
        and cooldown.whirlwind.ready
        and weapon.size > 0
        and rage.hi <= state.stance_rage_limit
        and (state.warrior_nearby_enemies > 1 or state.stance_rage_kept >= action.whirlwind.cost)
end)

-- Shield Bash can be used from Battle Stance with a shield. Only prepare Pummel if the
-- interrupt and its real end are both known, and the two presses can fit in the window.
spec:RegisterStateExpr("fury_pummel_stance", function()
    if
        not state.spec.fury
        or not state.warrior_field
        or state.combat == 0
        or state.offset ~= 0
        or not state.OnToggleDisplay("interrupts")
        or not state.warrior_attack_target
        or not buff.battle_stance.up
        or not target.within5
        or target.outside5
        or not debuff.casting.up
        or debuff.casting.v2 ~= 0
        or not state.pve_priority_interrupt
        or not action.pummel.known
        or action.pummel.disabled
        or state.stance_rage_kept < action.pummel.cost
        or not cooldown.berserker_stance.ready
    then
        return false
    end
    local deadline = Facade.TargetInterruptDeadline()
    if not deadline then
        return false
    end
    local remaining = deadline - state.query_time
    local gcd = cooldown.global_cooldown.remains
    if
        equipped.shield
        and action.shield_bash.known
        and not action.shield_bash.disabled
        and rage.lo >= action.shield_bash.cost
        and max(gcd, cooldown.shield_bash.remains) < remaining
    then
        return false
    end
    return max(gcd, cooldown.pummel.remains, 1) + state.latency < remaining
end)

local function furyAttackDelayed(key, horizon)
    local ability = state.action[key]
    return not ability.known
        or ability.disabled
        or state.cooldown[key].remains >= horizon
        or state.rage.timeToLo(ability.cost) > horizon
end

spec:RegisterStateExpr("fury_overpower_opportunity", function()
    if not action.overpower.known or action.overpower.disabled then
        return false
    end
    if not state.fury_whirlwind_available then
        return rage.lo < 25
            or (action.battle_stance.known and buff.battle_stance.up and action.rend.known and debuff.rend.up)
    end
    if rage.lo >= 25 or state.execute_phase or state.warrior_nearby_enemies > 1 then
        return false
    end
    -- Leave the next GCD for a core attack if a swing can fund it before then. This also
    -- allows the 1-second shared stance cooldown to finish before Berserker is needed again.
    return furyAttackDelayed("whirlwind", gcd.max) and furyAttackDelayed("bloodthirst", gcd.max)
end)

spec:RegisterStateExpr("fury_overpower_window", function()
    return action.overpower.known
        and not action.overpower.disabled
        and buff.overpower_ready.up
        and rage.lo >= action.overpower.cost
        and cooldown.overpower.remains < buff.overpower_ready.remains
end)

-- A queued Heroic Strike/Cleave replaces the white hit. Budget for its normal main-hand
-- Rage as well as the listed cost when deciding whether the available Rage is surplus.
spec:RegisterStateExpr("warrior_mainhand_rage", function()
    return ceil(mainhandWhiteRage(weapon.size, swingBase(1), mainhand_speed))
end)

spec:RegisterStateExpr("fury_maintains_rend", function()
    return action.rend.known
        and not action.rend.disabled
        and state.settings.wowsims_rend_weave
        and buff.battle_stance.up
        and not state.arms_skip_rend
end)

-- A measured remaining lifetime wins over classification. Without a measurement, only
-- a durable enemy supports spending a full bleed, and a dying enemy never does.
spec:RegisterStateExpr("fury_rend_worthwhile", function()
    if state.execute_phase then
        return false
    end
    local duration = REND_DURATION[knownRank(REND)]
    if not duration then
        return false
    end
    local lifetime = state.target.real_ttd
    if lifetime < 3600 then
        return lifetime - state.offset - state.delay >= debuff.rend.remains + duration
    end
    local upper = Facade.TargetHealthUpperFraction()
    return (upper == nil or upper > 0.2) and state.warrior_durable
end)

-- Give the shout two attack globals to cover. Without a measured lifetime, use the
-- existing pull evidence for an elite, an engaged pack, or an enemy that has already lasted.
spec:RegisterStateExpr("fury_shout_worthwhile", function()
    local lifetime = state.target.real_ttd
    if lifetime < 3600 then
        return lifetime - state.offset - state.delay >= 2 * gcd.max
    end
    return state.warrior_nearby_enemies > 1 or state.warrior_sustained_target
end)

-- Before the core attacks are learned, an armor GCD leaves Rage for an Overpower proc or an imminent Rend.
spec:RegisterStateExpr("fury_sunder_reserve", function()
    if state.fury_whirlwind_available or action.bloodthirst.known then
        return 30
    end
    local reserve = action.overpower.known and not action.overpower.disabled and action.overpower.cost or 0
    if state.fury_maintains_rend and debuff.rend.remains <= gcd.max then
        return max(reserve, action.rend.cost)
    end
    return reserve
end)

-- Keep enough Rage for the next global, including a possible dodge proc in Battle Stance.
spec:RegisterStateExpr("fury_gcd_reserve", function()
    local reserve = 0
    if action.bloodthirst.known and not action.bloodthirst.disabled and cooldown.bloodthirst.remains <= gcd.max then
        reserve = action.bloodthirst.cost
    end
    if state.fury_whirlwind_available and buff.berserker_stance.up and cooldown.whirlwind.remains <= gcd.max then
        reserve = max(reserve, action.whirlwind.cost)
    end
    if action.overpower.known and not action.overpower.disabled and buff.battle_stance.up then
        reserve = max(reserve, action.overpower.cost)
    end
    if debuff.rend.remains <= gcd.max and state.fury_maintains_rend and state.fury_rend_worthwhile then
        reserve = max(reserve, action.rend.cost)
    end
    return reserve
end)

spec:RegisterStateExpr("fury_heroic_reserve", function()
    local reserve = state.fury_gcd_reserve
    return reserve > 0 and state.warrior_mainhand_rage + reserve or 0
end)

-- A strike queued in the client is paid on the next swing. The simulator already reserves strikes it queues itself.
spec:RegisterStateExpr("fury_filler_rage", function()
    if queuedSwing and buff[queuedSwing].up then
        return max(0, rage.lo - action[queuedSwing].cost)
    end
    return rage.lo
end)

spec:RegisterStateExpr("fury_wait_for_bash", function()
    return state.toggle.interrupts
        and debuff.casting.up
        and debuff.casting.v2 == 0
        and equipped.shield
        and action.shield_bash.known
        and not action.shield_bash.disabled
        and cooldown.shield_bash.remains <= 1.5
end)

-- The execute phase: Execute's plain usability window (the target's health is secret on Forever).
spec:RegisterStateExpr("execute_phase", function()
    return reactive(EXECUTE)
end)

local function isPvE()
    local _, instanceType = Facade.IsInInstance()
    return instanceType == "none" or instanceType == "party" or instanceType == "raid" or instanceType == "scenario"
end

local function isOpenWorld()
    return Facade.IsInInstance() == false and Facade.IsInRaid() == false
end

local function hostileTarget()
    return plain(Facade.UnitExists("target")) == true
        and plain(Facade.UnitCanAttack("player", "target")) == true
        and plain(Facade.UnitIsDeadOrGhost("target")) == false
end

spec:RegisterStateExpr("warrior_pvp_target", function()
    if combat == 0 or plain(Facade.UnitIsPlayer("target")) ~= true then
        return false
    end
    local _, instance = Facade.IsInInstance()
    return (instance == "none" or instance == "arena" or instance == "pvp")
        and hostileTarget()
        and plain(Facade.UnitAffectingCombat("target")) == true
end)

spec:RegisterStateExpr("warrior_pvp_interrupt", function()
    return debuff.casting.up
        and target.within5
        and not target.outside5
        and state.warrior_pvp_target
        and Facade.TargetCastInterruptible()
end)

spec:RegisterStateExpr("arms_pve_target", function()
    return isPvE() and hostileTarget() and plain(Facade.UnitIsPlayer("target")) == false and not target.is_dummy
end)

-- Short outdoor pulls need a different rage budget than sustained fights.
spec:RegisterStateExpr("arms_open_world", function()
    return isOpenWorld() and state.arms_pve_target and not boss and not target.is_boss
end)

spec:RegisterStateExpr("prot_pve_target", function()
    return state.spec.protection and isPvE() and hostileTarget() and plain(Facade.UnitIsPlayer("target")) == false
end)

spec:RegisterStateExpr("prot_contextual", function()
    local _, instanceType = Facade.IsInInstance()
    return state.prot_pve_target and not target.is_dummy and instanceType ~= "raid" and not Facade.IsInRaid()
end)

-- The selected add may be ordinary while its party is fighting a boss.
spec:RegisterStateExpr("prot_ordinary_pull", function()
    return combat > 0
        and state.prot_contextual
        and state.prot_attack_target
        and not boss
        and not target.is_boss
        and recovery.outsideBossEncounter()
end)

local function warriorFieldContext()
    return warriorFieldInstance()
        and (
            state.level < 60
            or not (state.boss or state.target.is_boss) and (not state.spec.fury or recovery.outsideBossEncounter())
        )
end

spec:RegisterStateExpr("warrior_field", function()
    return state.arms_pve_target and warriorFieldContext()
end)

-- Preparing a stance between kills is a self action, including while the last mob's corpse is selected.
spec:RegisterStateExpr("fury_prepull_stance", function()
    return combat == 0
        and not buff.battle_stance.up
        and not (buff.defensive_stance.up and equipped.shield)
        and rage.hi <= state.stance_rage_limit
        and not state.mounted
        and not target.is_dummy
        and not (plain(Facade.UnitIsPlayer("target")) == true and hostileTarget())
        and warriorFieldContext()
end)

spec:RegisterStateExpr("warrior_durable", function()
    local classification = plain(Facade.UnitClassification("target"))
    return target.is_boss or classification == "elite" or classification == "rareelite" or classification == "worldboss"
end)

-- An invalid target must not select the raid priority just because the contextual predicate is false.
spec:RegisterStateExpr("prot_sustained", function()
    return state.prot_pve_target and not state.prot_contextual
end)

-- Normal and rare enemies get the short-pull budget in dungeons as well as outdoors.
-- This is a classification rule, not an estimate of hidden remaining health or lifespan.
spec:RegisterStateExpr("prot_short_pull", function()
    return state.prot_contextual and not boss and not target.is_boss and state.arms_short_pull
end)

spec:RegisterStateExpr("prot_adventuring", function()
    return state.prot_pve_target and (level < 60 or state.arms_open_world)
end)

spec:RegisterStateExpr("prot_leveling", function()
    return level < 60 and state.prot_adventuring
end)

spec:RegisterStateExpr("prot_interrupt_window", function()
    local casting = debuff.casting
    -- Stop channels promptly. Give active Block a brief chance to catch a swing during a hard cast.
    -- The hostile cast end is hidden, so don't time Bash from the modeled duration.
    return casting.up and (casting.v3 == 1 or buff.shield_block.down or now - casting.applied >= 0.25)
end)

-- Session-only observations. START alone does not prove interruptibility: the facade's target cast is modelled,
-- and a NOT_INTERRUPTIBLE event can follow START. Remember only an explicit INTERRUPTIBLE event for the same
-- active, readable target. A later uninterruptible spell does not erase a type's proven interruptible spell.
local casterIDs, casterSlots, nextCasterSlot = {}, {}, 1
local CASTER_SLOTS = 64
local pendingCasterGUID, pendingCasterID, pendingCastBar = false, 0, 0
local function clearProtectionCast()
    pendingCasterGUID, pendingCasterID, pendingCastBar = false, 0, 0
end

local function protectionCasterTarget()
    if
        not state.spec.protection
        or not isPvE()
        or plain(Facade.UnitExists("target")) ~= true
        or plain(Facade.UnitCanAttack("player", "target")) ~= true
        or plain(Facade.UnitIsPlayer("target")) ~= false
        or plain(Facade.UnitIsDeadOrGhost("target")) ~= false
    then
        return
    end
    local guid = plain(Facade.UnitGUID("target"))
    if type(guid) ~= "string" then
        return
    end
    local id = state.target.npcid
    if id > 0 then
        return guid, id
    end
end

local function beginProtectionCast(_, _, _, _, bar)
    clearProtectionCast()
    local guid, id = protectionCasterTarget()
    if guid then
        pendingCasterGUID, pendingCasterID = guid, id
        bar = plain(bar)
        pendingCastBar = type(bar) == "number" and bar or 0
    end
end

local function rememberProtectionCaster()
    if not pendingCasterGUID then
        return
    end
    local guid, id = protectionCasterTarget()
    if guid ~= pendingCasterGUID or id ~= pendingCasterID then
        clearProtectionCast()
        return
    end
    if not casterIDs[id] then
        local replaced = casterSlots[nextCasterSlot]
        if replaced then
            casterIDs[replaced] = nil
        end
        casterIDs[id], casterSlots[nextCasterSlot] = true, id
        nextCasterSlot = nextCasterSlot % CASTER_SLOTS + 1
    end
end

local function endProtectionCast(event, _, _, _, fourth, fifth)
    local bar =
        plain((event == "UNIT_SPELLCAST_CHANNEL_STOP" or event == "UNIT_SPELLCAST_INTERRUPTED") and fifth or fourth)
    if type(bar) == "number" and bar ~= 0 and pendingCastBar ~= 0 and bar ~= pendingCastBar then
        return -- A delayed stop for the preceding cast must not clear the new active cast.
    end
    clearProtectionCast()
end

spec:RegisterUnitEvent("UNIT_SPELLCAST_START", "target", nil, beginProtectionCast)
spec:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_START", "target", nil, beginProtectionCast)
spec:RegisterUnitEvent("UNIT_SPELLCAST_INTERRUPTIBLE", "target", nil, rememberProtectionCaster)
spec:RegisterUnitEvent("UNIT_SPELLCAST_STOP", "target", nil, endProtectionCast)
spec:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_STOP", "target", nil, endProtectionCast)
spec:RegisterUnitEvent("UNIT_SPELLCAST_INTERRUPTED", "target", nil, endProtectionCast)
spec:RegisterUnitEvent("UNIT_SPELLCAST_FAILED", "target", nil, clearProtectionCast)
spec:RegisterUnitEvent("UNIT_SPELLCAST_FAILED_QUIET", "target", nil, clearProtectionCast)
spec:RegisterEvent("PLAYER_TARGET_CHANGED", clearProtectionCast)
spec:RegisterEvent("PLAYER_ENTERING_WORLD", clearProtectionCast)

spec:RegisterStateExpr("prot_bash_reserve", function()
    if combat == 0 or not state.prot_pve_target or not state.toggle.interrupts then
        return 0
    end
    local bashCooldown = cooldown.shield_bash.remains
    if
        bashCooldown > 1.5
        or not equipped.shield
        or not (buff.defensive_stance.up or buff.battle_stance.up)
        or not target.within5
        or target.outside5
        or not action.shield_bash.known
        or state:IsDisabled("shield_bash", true)
    then
        return 0
    end

    local casting = debuff.casting
    if casting.up then
        -- Hostile cast ends are estimated. Release Rage if Bash cannot fit in the remaining forecast.
        if casting.v2 ~= 0 or max(bashCooldown, cooldown.global_cooldown.remains) >= casting.remains then
            return 0
        end
    elseif not state.prot_contextual or not casterIDs[target.npcid] then
        return 0
    end
    return action.shield_bash.cost
end)

spec:RegisterStateExpr("prot_current_rage", function()
    -- An icon offered now must leave the reserve even if another swing is forecast before it.
    return min(rage.lo, rage.actual_lo or rage.lo)
end)

local partyUnits = { "party1", "party2", "party3", "party4" }

spec:RegisterEvent("NAME_PLATE_UNIT_ADDED", function(_, unit)
    unit = plain(unit)
    if type(unit) == "string" then
        warriorPlates[unit] = unit .. "target"
        pull.updated, area.updated = -1, -1
    end
end)

spec:RegisterEvent("NAME_PLATE_UNIT_REMOVED", function(_, unit)
    unit = plain(unit)
    if type(unit) == "string" then
        warriorPlates[unit] = nil
        pull.updated, area.updated = -1, -1
    end
end)

spec:RegisterEvent("PLAYER_TARGET_CHANGED", function()
    pull.updated, area.updated = -1, -1
end)

spec:RegisterEvent("PLAYER_ENTERING_WORLD", function()
    pull.updated, area.updated = -1, -1
end)

local function warriorVictim(unit)
    if plain(Facade.UnitIsUnit(unit, "player")) == true then
        return true, false
    end
    if not state.solo and plain(Facade.UnitExists(unit)) == true then
        for _, member in ipairs(partyUnits) do
            if plain(Facade.UnitIsUnit(unit, member)) == true then
                return false, true, member
            end
        end
    end
    return false, false
end

local areaRadii = { 5, 8, 10 }

local function areaDistance(unit, melee)
    local _, upper = Facade.LibRangeCheck:GetRange(unit)
    upper = plain(upper)
    if type(upper) == "number" and upper <= 5 then
        return upper
    end
    if melee and plain(C_Spell.IsSpellInRange(melee, unit)) == true then
        return 5
    end
    return type(upper) == "number" and upper or math.huge
end

local function protectionArea()
    local time = state.now
    if area.updated == time then
        return area
    end
    area.updated, area.onMe = time, false
    for _, radius in ipairs(areaRadii) do
        area.count[radius], area.visible[radius], area.engaged[radius] = 0, 0, false
    end

    local guid = plain(Facade.UnitGUID("target"))
    local melee = REND[knownRank(REND)] or SUNDER_ARMOR[knownRank(SUNDER_ARMOR)]
    local targetDistance = areaDistance("target", melee)
    local targetEngaged = Facade.TargetInPlayerCombat() == true

    for unit, victim in pairs(warriorPlates) do
        if
            plain(Facade.UnitExists(unit)) == true
            and plain(Facade.UnitCanAttack("player", unit)) == true
            and plain(Facade.UnitIsPlayer(unit)) == false
            and plain(Facade.UnitIsDead(unit)) == false
        then
            local distance = areaDistance(unit, melee)
            local same = plain(Facade.UnitIsUnit(unit, "target"))
            if same == nil and guid then
                local other = plain(Facade.UnitGUID(unit))
                if other then
                    same = guid == other
                end
            end
            if same == true then
                targetDistance = min(targetDistance, distance)
            end

            if distance <= areaRadii[#areaRadii] then
                local onMe, inParty = warriorVictim(victim)
                local engaged = plain(Facade.UnitAffectingCombat(unit)) == true
                    and (
                        onMe
                        or inParty
                        or plain(Facade.UnitInParty(victim)) == true
                        or type(Facade.UnitThreatSituation("player", unit)) == "number"
                    )
                area.onMe = area.onMe or engaged and onMe
                for _, radius in ipairs(areaRadii) do
                    if distance <= radius then
                        area.visible[radius] = area.visible[radius] + 1
                        if same == false then
                            area.count[radius] = area.count[radius] + 1
                        end
                        area.engaged[radius] = area.engaged[radius] or engaged
                    end
                end
            end
        end
    end

    area.targetMelee = targetDistance <= 5
    for _, radius in ipairs(areaRadii) do
        local hasTarget = targetDistance <= radius
        -- Two independently observed plates prove two enemies even when the client hides their link to the target.
        area.count[radius] = max(area.visible[radius], area.count[radius] + (hasTarget and 1 or 0))
        area.engaged[radius] = area.engaged[radius] or hasTarget and targetEngaged
    end
    return area
end

local function protectionAreaCount(radius, needsMeleeTarget)
    -- The contextual priority requires a living, hostile NPC selected before sampling its range.
    if state.combat == 0 or not state.prot_contextual then
        return 0
    end
    local current = protectionArea()
    if needsMeleeTarget and not current.targetMelee or not current.engaged[radius] then
        return 0
    end
    if not state.prot_attack_target then
        local _, instance = Facade.IsInInstance()
        local role = Facade.GroupRole("player")
        if instance ~= "party" or not (role == "TANK" or role == "NONE" and current.onMe) then
            return 0
        end
    end
    local count = current.count[radius]
    if state.max_targets == 1 or state.toggle.mode == "single" then
        return min(count, 1)
    elseif state.toggle.mode == "aoe" then
        return max(count, state.active_enemies)
    end
    return count
end

do
    local builders = {}
    for _, ranks in ipairs({ SHIELD_SLAM, REVENGE, SUNDER_ARMOR }) do
        for _, id in ipairs(ranks) do
            builders[id] = true
        end
    end
    recovery = Hekili:NewTankRecovery(spec, {
        specKey = "protection",
        plates = warriorPlates,
        meleeSpell = function()
            return SUNDER_ARMOR[knownRank(SUNDER_ARMOR)]
                or REVENGE[knownRank(REVENGE)]
                or SHIELD_SLAM[knownRank(SHIELD_SLAM)]
        end,
        safePack = function()
            return Facade.DebuffCount(20511, GetTime()) == 0
        end,
        usableBuilder = function(guid, time)
            return not guid or not Facade.DebuffBlocked("sunder_armor", time, guid)
        end,
        classifyCast = function(id)
            if builders[id] then
                return "builder"
            end
            if id == 355 then
                return "rescue"
            end
        end,
    })
    spec:RegisterStateExpr("prot_loose_victim", function()
        local current = recovery.evidence()
        return current and current.loose or false
    end)

    spec:RegisterStateExpr("prot_recovery_pack", function()
        local current = recovery.evidence()
        return current and current.other or false
    end)

    spec:RegisterStateExpr("prot_clap_pickup", function()
        local current = recovery.evidence(true)
        return current and current.other or false
    end)

    local function canUseOnNextGCD(spell, rage)
        local action = state.action[spell]
        return action.known
            and not action.disabled
            and rage >= action.cost
            and state:IsUsable(spell)
            and state.cooldown[spell].remains <= state.gcd.remains
    end

    local function canBuildThreat(current, rage)
        return (
            current.builder
            and state.weapon.size > 0
            and state.action.sunder_armor.known
            and not state.action.sunder_armor.disabled
            and rage >= state.action.sunder_armor.cost
        )
            or canUseOnNextGCD("revenge", rage)
            or canUseOnNextGCD("shield_slam", rage)
    end

    spec:RegisterStateExpr("prot_recovery_block", function()
        local current = recovery.evidence()
        if not current or not current.other or not state.prot_melee_target then
            return false
        end
        -- Block is off the GCD. Keep enough Rage for the best threat action available after it.
        local rage = state.prot_current_rage
            - action.shield_block.cost
            - (debuff.casting.up and state.prot_bash_reserve or 0)
        if canUseOnNextGCD("thunder_clap", state.prot_current_rage) then
            return canUseOnNextGCD("thunder_clap", rage)
        end
        return canBuildThreat(current, rage)
    end)

    spec:RegisterStateExpr("prot_recover_threat", function()
        local current = recovery.evidence()
        if not current or not current.other or state.weapon.size <= 0 then
            return false
        end
        local rage = state.prot_current_rage - (debuff.casting.up and state.prot_bash_reserve or 0)
        -- Clap is centered on us; a positive melee check on the loose mob puts it within the radius.
        -- Re-read the victim and threat after its real cast, including packs larger than its four-target cap.
        if canUseOnNextGCD("thunder_clap", rage) then
            return false
        end
        return canBuildThreat(current, rage)
    end)
end

local function observePullEnemy(guid, time)
    if guid and not pullFirstSeen[guid] then
        pullFirstSeen[guid] = time
    end
end

local function durableRendEnemy(unit, guid, time)
    local classification = plain(Facade.UnitClassification(unit))
    if classification ~= "elite" and classification ~= "rareelite" and classification ~= "worldboss" then
        return false
    end
    return Facade.DebuffImmunity("rend", guid, time) == nil
end

local function warriorPull()
    local time = state.now
    local guid = plain(Facade.UnitGUID("target"))
    local tank, fury = state.spec.protection, state.spec.fury
    if pull.updated == time and pull.target == guid and pull.tank == tank and pull.fury == fury then
        return pull
    end

    -- Sample live units once for all priority evaluations at this instant.
    pull.updated, pull.target, pull.tank, pull.fury = time, guid, tank, fury
    pull.nearby, pull.melee = 0, 0
    pull.spreadTargets, pull.rendSpreadTargets = 0, 0
    pull.currentMelee, pull.currentRendEligible = false, false
    pull.rendExpires, pull.sunderExpires = 0, 0
    pull.packLoose, pull.nearbyOnMe, pull.nearbyMeleeOnMe = false, false, false
    local onMe, onParty, member = warriorVictim("targettarget")
    local role = tank and not state.solo and Facade.GroupRole("player")
    pull.threatRole = role ~= "HEALER" and role ~= "DAMAGER"
    pull.otherTank = member and Facade.GroupRole(member) == "TANK" or false
    local status = not state.solo and plain(Facade.UnitThreatSituation("player", "target")) or nil
    pull.status, pull.onMe = status, onMe
    pull.targetEngaged = plain(Facade.UnitAffectingCombat("target")) == true and (onMe or onParty or status ~= nil)
    pull.targetLoose = pull.targetEngaged and onParty and (status == nil or status < 2)
    if pull.targetEngaged and (tank or state.combat > 0) then
        observePullEnemy(guid, time)
    elseif guid then
        pullFirstSeen[guid] = nil
    end
    if (pull.targetEngaged or state.solo) and state.target.within8 and not state.target.outside8 then
        pull.nearby = 1
        if state.target.within5 and not state.target.outside5 then
            pull.melee = 1
        end
    end
    if tank and pull.targetEngaged and state.target.within5 and not state.target.outside5 then
        pull.spreadTargets, pull.currentMelee = 1, true
        if durableRendEnemy("target", guid, time) and not state.arms_skip_rend then
            pull.rendSpreadTargets, pull.currentRendEligible = 1, true
        end
        -- The cycle simulation virtualizes debuff.* to absent. Read the current target's plain belief
        -- through the public client API, retaining only expiry numbers in this once-per-instant sample.
        for i = 1, 40 do
            local aura = Facade.C_UnitAuras.GetDebuffDataByIndex("target", i)
            if not aura then
                break
            end
            local expires = aura.expirationTime == 0 and math.huge or aura.expirationTime
            if rend_ids[aura.spellId] then
                pull.rendExpires = expires
            elseif sunder_ids[aura.spellId] then
                pull.sunderExpires = expires
            end
        end
    end

    -- Fury's Whirlwind reaches beyond melee. A positive melee spell check or the upper end
    -- of a readable range bracket bounds each engaged enemy's distance from the player.
    local meleeProbe = REND[knownRank(REND)]
    for plate, victim in pairs(warriorPlates) do
        local plateGUID = plain(Facade.UnitGUID(plate))
        local distinct = guid and plateGUID and plateGUID ~= guid
        if fury and (not guid or not plateGUID) then
            distinct = plain(Facade.UnitIsUnit(plate, "target")) == false
        end
        if
            distinct
            and plain(Facade.UnitExists(plate)) == true
            and plain(Facade.UnitCanAttack("player", plate)) == true
            and plain(Facade.UnitIsPlayer(plate)) == false
            and plain(Facade.UnitIsDead(plate)) == false
            and plain(Facade.UnitAffectingCombat(plate)) == true
        then
            local plateOnMe, plateOnParty, plateMember = warriorVictim(victim)
            if
                plateOnMe
                or plateOnParty
                or fury and type(plain(Facade.UnitThreatSituation("player", plate))) == "number"
            then
                if tank then
                    observePullEnemy(plateGUID, time)
                end
                local distance
                if fury then
                    distance = areaDistance(plate, meleeProbe)
                elseif meleeProbe and plain(C_Spell.IsSpellInRange(meleeProbe, plate)) == true then
                    distance = 5
                end
                if distance and distance <= 8 then
                    pull.nearby = pull.nearby + 1
                    if distance <= 5 then
                        pull.melee = pull.melee + 1
                    end
                    if tank then
                        pull.spreadTargets = pull.spreadTargets + 1
                        if durableRendEnemy(plate, plateGUID, time) then
                            pull.rendSpreadTargets = pull.rendSpreadTargets + 1
                        end
                        pull.nearbyOnMe = pull.nearbyOnMe or plateOnMe
                        local _, creatureType = Facade.UnitCreatureType(plate)
                        pull.nearbyMeleeOnMe = pull.nearbyMeleeOnMe or (plateOnMe and plain(creatureType) ~= 4)
                        if plateOnParty and not pull.packLoose and Facade.GroupRole(plateMember) ~= "TANK" then
                            local plateThreat = plain(Facade.UnitThreatSituation("player", plate))
                            pull.packLoose = plateThreat == nil or plateThreat < 2
                        end
                    end
                end
            end
        end
    end
    return pull
end

-- A normal target that has already survived twelve seconds of combat can merit armor reduction.
-- Use observed time on this particular enemy, never the predicted duration of a queued action.
spec:RegisterStateExpr("warrior_sustained_target", function()
    if combat == 0 or not state.warrior_field then
        return false
    end
    local current = warriorPull()
    local since = pullFirstSeen[current.target]
    return current.targetEngaged and (state.warrior_durable or since ~= nil and state.now - since >= 12)
end)

spec:RegisterStateExpr("prot_threat_spend", function()
    if combat == 0 or solo or not state.prot_contextual then
        return false
    end
    local current = warriorPull()
    if not current.threatRole or current.otherTank then
        return false
    end
    if debuff.taunt.up then
        return true
    end
    local engagedAt = pullFirstSeen[current.target]
    return current.targetEngaged
        and (
            current.status == 2
            or current.targetLoose
            or (engagedAt ~= nil and current.status ~= 3 and query_time - engagedAt <= 3)
        )
end)

spec:RegisterStateExpr("prot_pack_threat_spend", function()
    return combat > 0
        and not solo
        and state.prot_contextual
        and state.max_targets ~= 1
        and state.toggle.mode ~= "single"
        and warriorPull().threatRole
        and warriorPull().packLoose
end)

-- Execute spends the entire remaining pool. Use a legal current stance on a controlled, short
-- single-target fight without consuming Rage reserved for an interrupt or mitigation.
local function controlledShortPull()
    if
        state.combat == 0
        or not state.prot_attack_target
        or not state.prot_short_pull
        or state.true_active_enemies > 1
        or state.prot_threat_spend
        or state.prot_pack_threat_spend
    then
        return false
    end
    local current = warriorPull()
    return current.targetEngaged
        and current.nearby <= 1
        and (state.solo or current.otherTank or current.status == 3 and current.onMe)
end

spec:RegisterStateExpr("prot_controlled_finisher", function()
    return state.prot_dump_reserve == 0 and controlledShortPull()
end)

-- Do not mistake the display's forced Single mode for the number of mobs in reach.
spec:RegisterStateExpr("prot_single_pull", function()
    return state.true_active_enemies == 1 and protectionArea().count[8] == 1
end)

local function protectionHealth()
    return Facade.PlayerHealthFraction() or (state.health.known and state.health.pct / 100 or nil)
end

spec:RegisterStateExpr("prot_finishing_pull", function()
    if not state.prot_ordinary_pull or not state.prot_single_pull or not controlledShortPull() then
        return false
    end
    local health = protectionHealth()
    if not health or health <= 0.5 then
        return false
    end
    local upper = Facade.TargetHealthUpperFraction()
    return upper ~= nil and upper > 0 and upper <= 0.2 or state.execute_phase
end)

-- Block can open Revenge. A live proc already supplies the attack on a controlled single;
-- under pressure Block can lead if its cost still leaves the proc and interrupt affordable.
spec:RegisterStateExpr("prot_opening_block", function()
    if state.prot_finishing_pull then
        return false
    end
    local budget = state.prot_current_rage - action.shield_block.cost - state.prot_bash_reserve
    local single = state.prot_single_pull
    local health = protectionHealth()
    if
        action.revenge.known
        and not action.revenge.disabled
        and buff.revenge_usable.up
        and cooldown.revenge.remains <= gcd.remains
    then
        return (not single or health ~= nil and health <= 0.5) and budget >= action.revenge.cost
    end
    return not (
        single
        and health ~= nil
        and health > 0.5
        and action.shield_slam.known
        and not action.shield_slam.disabled
        and action.shield_slam.ready
        and budget < action.shield_slam.cost
    )
end)

spec:RegisterStateExpr("prot_nearby_enemies", function()
    return protectionAreaCount(8)
end)

spec:RegisterStateExpr("prot_cleave_targets", function()
    return protectionAreaCount(5, true)
end)

spec:RegisterStateExpr("prot_shout_targets", function()
    return protectionAreaCount(10)
end)

local function warriorEnemyCount(radius)
    if state.combat == 0 or not state.warrior_field then
        return 0
    end
    local current = warriorPull()
    if not current.targetEngaged then
        return 0
    end
    local count = radius == 5 and current.melee or current.nearby
    return (state.max_targets == 1 or state.toggle.mode == "single") and min(count, 1) or count
end

spec:RegisterStateExpr("warrior_nearby_enemies", function()
    return warriorEnemyCount(8)
end)

spec:RegisterStateExpr("fury_cleave_targets", function()
    return warriorEnemyCount(5)
end)

spec:RegisterStateExpr("warrior_attack_target", function()
    if not hostileTarget() then
        return false
    end
    local _, instance = Facade.IsInInstance()
    if instance == "party" or instance == "scenario" then
        return target.is_dummy or state.arms_pve_target and warriorPull().targetEngaged
    end
    if instance == "none" and combat > 0 and state.warrior_field and state.false_start == 0 then
        return plain(Facade.UnitAffectingCombat("target")) == true
    end
    return instance == "raid" or instance == "none" or instance == "pvp" or instance == "arena"
end)

spec:RegisterStateExpr("prot_attack_target", function()
    if not state.prot_pve_target then
        return false
    end
    if state.prot_sustained or warriorPull().targetEngaged then
        return true
    end
    -- A selected outdoor enemy is a pull cue; instance targets must already be fighting us or our party.
    if combat == 0 then
        return state.arms_open_world
    end
    return state.arms_open_world
        and (state.false_start > 0 or solo and plain(Facade.UnitAffectingCombat("target")) == true)
end)

spec:RegisterStateExpr("warrior_start_attack", function()
    local eligible
    if state.warrior_pvp_target then
        eligible = true
    elseif state.spec.protection then
        eligible = state.prot_contextual and state.prot_attack_target
    else
        eligible = state.warrior_field
            and state.warrior_attack_target
            and (combat == 0 or state.false_start > 0 or plain(Facade.UnitAffectingCombat("target")) == true)
    end
    if
        not eligible
        or weapon.size == 0
        or not target.within5
        or target.outside5
        or plain(IsCurrentSpell(6603)) ~= false
        or buff.warrior_autoattacking.up
    then
        return false
    end
    return true
end)

-- Existing saved Protection lists can still refer to the original expression.
spec:RegisterStateExpr("prot_start_attack", function()
    return state.spec.protection and state.warrior_start_attack
end)

spec:RegisterHook("CanAcceptCycleTarget", function(key)
    if state.spec.protection and (key == "rend" or key == "sunder_armor") then
        local current = warriorPull()
        return current.currentMelee and (key ~= "rend" or current.currentRendEligible)
    end
end)

local function protectionSpreadTargets(rend)
    if state.combat == 0 or not state.prot_contextual or state.max_targets == 1 or state.toggle.mode == "single" then
        return 0
    end
    local current = warriorPull()
    if not current.targetEngaged then
        return 0
    end
    if state.cycleInfo.selected then
        return rend and current.rendSpreadTargets or current.spreadTargets
    end
    -- The global aura count includes the current target. If it is missing its aura, exclude it from
    -- the comparison: it cannot prove that ANOTHER eligible unit needs a cast. Forecast-only current
    -- applications remain conservative until observed, and expiry is checked at the forecast's time.
    if rend then
        return current.rendSpreadTargets
            - (current.currentRendEligible and current.rendExpires <= state.query_time and 1 or 0)
    end
    -- These are confirmed units, never the assumed enemy count from forced AoE mode. The engine's
    -- cycle icon asks the player to select a target; it cannot rank individual threat or time to die.
    return current.spreadTargets - (current.currentMelee and current.sunderExpires <= state.query_time and 1 or 0)
end

spec:RegisterStateExpr("prot_spread_targets", function()
    return protectionSpreadTargets(false)
end)

spec:RegisterStateExpr("prot_rend_spread_targets", function()
    return protectionSpreadTargets(true)
end)

spec:RegisterStateExpr("warrior_charge_range", function()
    return not action.rend.in_range and C_Spell.IsSpellInRange(CHARGE[1], "target") == true
end)

spec:RegisterStateExpr("warrior_intercept_range", function()
    return C_Spell.IsSpellInRange(INTERCEPT[1], "target") == true
end)

spec:RegisterStateExpr("prot_charge_range", function()
    return state.warrior_charge_range
end)

spec:RegisterStateExpr("prot_charge_ready", function()
    return action.charge.known and cooldown.charge.ready
end)

spec:RegisterStateExpr("prot_melee_target", function()
    if combat == 0 or not state.prot_pve_target then
        return false
    end
    if lastIncomingSwing > 0 and now - lastIncomingSwing <= 3 then
        return true
    end
    if warriorPull().nearbyMeleeOnMe then
        return true
    end
    return target.within5
        and not target.outside5
        and target.creature_type ~= "elemental"
        and debuff.casting.down
        and (solo or warriorPull().onMe)
end)

spec:RegisterStateExpr("prot_last_resort_taunt", function()
    return recovery.lastResort()
        and buff.defensive_stance.up
        and debuff.taunt.down
        and not Facade.DebuffBlocked("taunt", GetTime(), Facade.UnitGUID("target"))
end)

-- A tank still gains mitigation, threat and access to Revenge without a shield. In a dungeon,
-- confirm the enemy is actually tanked by us and the switch preserves even the upper Rage estimate.
spec:RegisterStateExpr("prot_shieldless_tanking", function()
    local _, instanceType = Facade.IsInInstance()
    if instanceType ~= "party" or solo or combat == 0 or not state.prot_contextual or weapon.size == 0 then
        return false
    end
    local current = warriorPull()
    return current.targetEngaged
        and current.onMe
        and (current.status == 2 or current.status == 3)
        and rage.hi <= state.stance_rage_limit
end)

spec:RegisterStateExpr("prot_offtanking", function()
    local _, instanceType = Facade.IsInInstance()
    if combat == 0 or instanceType ~= "raid" or not state.prot_pve_target or not target.is_boss then
        return false
    end
    local current = warriorPull()
    return current.targetEngaged
        and current.status ~= nil
        and current.status < 2
        and plain(Facade.UnitExists("targettarget")) == true
        and plain(Facade.UnitIsUnit("targettarget", "player")) == false
        and not current.nearbyOnMe
        and not state.prot_melee_target
end)

spec:RegisterStateExpr("prot_dump_reserve", function()
    local reserve = state.prot_bash_reserve
    if not buff.defensive_stance.up or not state.prot_pve_target then
        return reserve
    end
    if not state.prot_contextual then
        local status = not solo and plain(Facade.UnitThreatSituation("player", "target"))
        if type(status) ~= "number" or status < 2 then
            return reserve
        end
    end

    local horizon = 1.5
    local block = state.toggle.defensives
        and equipped.shield
        and state.prot_melee_target
        and action.shield_block.known
        and not action.shield_block.disabled
        and cooldown.shield_block.remains <= horizon
        and buff.shield_block.remains <= horizon
        and not state.prot_finishing_pull
    local slam = equipped.shield
            and action.shield_slam.known
            and not action.shield_slam.disabled
            and cooldown.shield_slam.remains <= horizon
            and action.shield_slam.cost
        or 0
    local revenge = action.revenge.known
            and not action.revenge.disabled
            and cooldown.revenge.remains <= horizon
            and (buff.revenge_usable.up or block)
            and action.revenge.cost
        or 0

    -- Shield Block is off the GCD. Shield Slam and Revenge compete for the next GCD.
    reserve = reserve + max(slam, revenge) + (block and action.shield_block.cost or 0)
    if reserve > 0 then
        reserve = reserve + state.warrior_mainhand_rage
    end
    return reserve
end)

-- Saved priorities can still refer to this condition. Humanoid type cannot establish weapon eligibility.
spec:RegisterStateExpr("prot_disarm_target", function()
    return false
end)

-- Keep the original condition available to saved custom priorities.
spec:RegisterStateExpr("arms_solo", function()
    return solo and state.arms_open_world
end)

spec:RegisterStateExpr("arms_short_pull", function()
    local classification = Facade.UnitClassification("target")
    return not issecretvalue(classification) and (classification == "normal" or classification == "rare")
end)

spec:RegisterStateExpr("arms_skip_rend", function()
    return state.arms_pve_target and Facade.DebuffImmunity("rend", Facade.UnitGUID("target"), now) ~= nil
end)

spec:RegisterStateExpr("arms_moving_humanoid", function()
    return target.creature_type == "humanoid" and target.moving
end)

local function lowRageBloodrageSafe()
    if state.rage.lo > 25 then
        return false
    end
    local inCombat = state.combat > 0
    if
        not inCombat
        and not (
            plain(Facade.UnitCanAttack("player", "target")) == true
            and state.target.within5
            and not state.target.outside5
        )
    then
        return false
    end
    local playerHealth = Facade.PlayerHealthFraction()
    if playerHealth == nil then
        return inCombat
    end
    return playerHealth >= BLOODRAGE_HEALTH_FLOOR / 100
end

spec:RegisterStateExpr("warrior_field_bloodrage_safe", function()
    return lowRageBloodrageSafe()
end)

-- Fury's field line checks health through the client. Require an actual swing opportunity for the four charges.
spec:RegisterStateExpr("fury_reckless_window", function()
    return weapon.size > 0
        and rage.lo <= 60
        and rage.hi <= rage.max - 20 -- the four charges generate 5 Rage each
        and not buff.reckless_swings.up
        and (plain(IsCurrentSpell(6603)) == true or buff.warrior_autoattacking.up)
        and (not state.execute_phase or state.warrior_nearby_enemies > 1)
end)

-- The player has stopped attacking and is moving with a pursuer in Howl range. The APL sets the low-health cutoff.
spec:RegisterStateExpr("fury_retreat", function()
    return state.OnToggleDisplay("defensives")
        and state.solo
        and state.arms_open_world
        and combat > 0
        and state.warrior_attack_target
        and state.moving
        and plain(IsCurrentSpell(6603)) == false
        and target.is_targeting_player
        and target.within10
        and not target.outside10
        and (target.moving or target.outside5)
        and debuff.casting.down
        and debuff.piercing_howl.down
        and debuff.hamstring.down
        and debuff.intimidating_shout.down
        and debuff.concussion_blow.down
end)

-- The selected mob cowers, but secondary enemies flee. Veto a visible bystander even if its range is uncertain.
spec:RegisterStateExpr("fury_lone_pursuer", function()
    if
        state.true_active_enemies ~= 1
        or (target.creature_type ~= "beast" and target.creature_type ~= "humanoid")
        or state.warrior_durable
        or debuff.rend.up
        or debuff.deep_wound.up
        or plain(C_Spell.IsSpellInRange(5246, "target")) ~= true
    then
        return false
    end
    local guid = plain(Facade.UnitGUID("target"))
    for unit in pairs(warriorPlates) do
        if
            plain(Facade.UnitExists(unit)) == true
            and plain(Facade.UnitCanAttack("player", unit)) ~= false
            and plain(Facade.UnitIsDead(unit)) ~= true
            and plain(Facade.UnitIsUnit(unit, "target")) ~= true
            and not (guid and guid == plain(Facade.UnitGUID(unit)))
        then
            local distance = plain(Facade.LibRangeCheck:GetRange(unit))
            if not distance or distance <= target.maxR + 8 then
                return false
            end
        end
    end
    return true
end)

spec:RegisterStateExpr("arms_bloodrage_safe", function()
    if not (isOpenWorld() or level < 60 and isPvE()) or plain(Facade.UnitIsPlayer("target")) == true then
        return true
    end
    return lowRageBloodrageSafe()
end)

spec:RegisterStateExpr("prot_bloodrage_safe", function()
    if not state.prot_contextual then
        return state.arms_bloodrage_safe
    end
    if action.revenge.known then
        return lowRageBloodrageSafe()
    end
    -- Keep the early kit's rage generation, while honoring an observed low-health result.
    local playerHealth = Facade.PlayerHealthFraction()
    return rage.lo <= 25 and (playerHealth == nil or playerHealth >= 0.65)
end)

-- Icy Veins' leveling advice: low rage, health to spare and time to keep attacking. 75% is this fork's conservative
-- health policy, not a guide threshold: the 25%-base-health cost can leave at least half of maximum health. An
-- unreadable health value never authorizes the cost. A durable target classification is positive evidence of an
-- attack opportunity; ordinary mobs' lifetime is unknown and target.time_to_die is not a usable estimate here.
spec:RegisterStateExpr("warrior_reckless_safe", function()
    if
        not (
            (state.spec.protection and state.prot_contextual and state.prot_attack_target)
            or (not state.spec.protection and state.warrior_field and state.warrior_attack_target)
        )
        or combat == 0
        or not action.reckless_swings.known
        or rage.hi > 25
        or (rage.actual_hi or rage.hi) > 25
        or buff.reckless_swings.up
        or weapon.size == 0
        or not target.within5
        or target.outside5
        or plain(IsCurrentSpell(6603)) ~= true
        or state.execute_phase
    then
        return false
    end
    if not state.warrior_durable then
        return false
    end
    local playerHealth = Facade.PlayerHealthFraction()
    return playerHealth ~= nil and playerHealth >= 0.75
end)

spec:RegisterStateExpr("prot_reckless_safe", function()
    return state.spec.protection and state.warrior_reckless_safe
end)

-- When the combat-log swing row is delayed, the current swing timer reads zero. A newer PLAYER_SWING on the
-- same cadence can still schedule the field Slam weave. The APL and the resource forecast decide if it is usable.
spec:RegisterHook("recheck", function(times)
    if
        state.this_action ~= "slam"
        or not state.spec.fury
        or not state.warrior_field
        or now ~= query_time
        or nextMH <= 0
        or nextMH > now
        or mainhand_speed <= 0
    then
        return
    end

    local _, _, _, _, pull, from, observed = Facade.UnitAttackSpeed("player")
    if not observed or observed <= state.swings.mh_actual + 0.001 or observed > now then
        return
    end

    local phase = (observed - nextMH) % mainhand_speed
    if min(phase, mainhand_speed - phase) > GRID then
        return -- the stock future swing clock cannot evaluate a different cadence
    end

    local remains = observed + mainhand_speed - now
    if pull and pull > 0 and abs(from - observed) < 0.001 then
        remains = remains - pull
    end
    if remains > 0 then
        -- Recheck the existing 300 ms post-swing window, or just after the next swing opens it.
        times[#times + 1] = (remains >= mainhand_speed - 0.3 and 0 or remains) + 0.01
    end
end)

-- The time to the next main-hand swing, ported from Hekili's Classic profile (Classic/Warrior.lua:462-575, without its
-- debug lines); the Slam weave reads it.
spec:RegisterStateExpr("mainhand_remains", function()
    -- out of combat no swing runs (nextMH is 0): anchor it at this evaluation, or its phase free-runs with the clock
    local mh = (nextMH == 0 and combat == 0) and now or nextMH
    if now == query_time then
        local real = mh - now
        return real > 0 and real or 0
    end
    if query_time <= mh then
        return mh - query_time
    end
    if mainhand_speed <= 0 then
        return 0
    end -- no swing speed read yet
    return mainhand_speed - (query_time - mh) % mainhand_speed
end)

-- The time to the next off-hand swing (translator-5: wowsims's MeleeAuto is the earlier hand), mainhand_remains's clock
-- on the off hand; with no off-hand weapon that hand never swings: 3600 s, so min() takes the main hand.
spec:RegisterStateExpr("offhand_remains", function()
    if offhand_speed <= 0 then
        return 3600 -- no off-hand weapon: that hand never swings (wowsims's NeverExpires)
    end
    local oh = (nextOH == 0 and combat == 0) and now or nextOH
    if now == query_time then
        local real = oh - now
        return real > 0 and real or 0
    end
    if query_time <= oh then
        return oh - query_time
    end
    return offhand_speed - (query_time - oh) % offhand_speed
end)

-- BEGIN generated settings: `make wowsims-settings` writes these lines from tools/wowsims/settings/warrior.lua
-- (edit that file, not these lines; tests/Forever/settings_generated_spec.lua)
local SETTINGS_SECTIONS = {
    rotation = { name = L["Rotation"], desc = L["Which abilities the priority recommends."] },
}
spec:RegisterSetting("sunder_armor", "help", {
    type = "select",
    name = "{spell:7386}",
    desc = L["None: never uses {spell:7386}. Help: stacks {spell:7386} to 5 on a single target. Maintain: also refreshes it before it runs out."],
    values = { none = L["None"], help = L["Help"], maintain = L["Maintain"] },
    sorting = { "none", "help", "maintain" },
    width = "full",
    section = SETTINGS_SECTIONS.rotation,
    spell = "sunder_armor",
}, "fury", "arms")
spec:RegisterSetting("overpower_weaving", true, {
    type = "toggle",
    name = L["{spell:7384} Weaving"],
    desc = L["Swaps to {spell:2457} for {spell:7384} when it becomes usable, then back to {spell:2458}."],
    width = "full",
    section = SETTINGS_SECTIONS.rotation,
    spell = "overpower",
}, "fury")
-- END generated settings

-- The wowsims.com priorities' switches (each .simc header's Setting lines), on the specs whose priority reads them.
-- Their keys keep the wowsims_ prefix (saved values); the text is the player's (SET-D); in the generated block's
-- Rotation card, after it (SET-D3 M7: one card title above them all).
spec:RegisterSetting("wowsims_recklessness", false, {
    type = "toggle",
    name = L["Use {spell:1719}"],
    desc = L["Recommends {spell:1719} when another use still fits in the fight or the fight is about to end, and lines your racial and trinket cooldowns up with it. Only with Stance Dance on."],
    width = "full",
    section = SETTINGS_SECTIONS.rotation,
    spell = "recklessness",
}, "arms")

-- on by default since the re-pin a4bb3482df (the Arms list's own default; owner-approved D-row): a saved value is kept
spec:RegisterSetting("wowsims_stance_dance", true, {
    type = "toggle",
    name = L["Stance Dance"],
    desc = L["Fights from {spell:2457}. On: leaves {spell:2458} at once for {spell:7384} or {spell:772}, and lets {spell:1719} swap to {spell:2458}. Off: goes back to {spell:2457} only when nothing else is ready."],
    width = "full",
    section = SETTINGS_SECTIONS.rotation,
}, "arms")

spec:RegisterSetting("wowsims_recklessness", false, {
    type = "toggle",
    name = L["Use {spell:1719}"],
    desc = L["Recommends {spell:1719} when another use still fits in the fight or the fight is about to end, and lines your racial and trinket cooldowns up with it."],
    width = "full",
    section = SETTINGS_SECTIONS.rotation,
    spell = "recklessness",
}, "fury")

-- Protection's execute group (re-pin a4bb3482df): both switches off, as wowsims's own list hides them
spec:RegisterSetting("wowsims_execute_swap", false, {
    type = "toggle",
    name = L["{spell:5308} Swap"],
    desc = L["Below 20% target health, swaps to {spell:2458} for {spell:5308}. Off: stays in {spell:71}."],
    width = "full",
    section = SETTINGS_SECTIONS.rotation,
    spell = "execute",
}, "protection")

spec:RegisterSetting("wowsims_recklessness", false, {
    type = "toggle",
    name = L["Use {spell:1719}"],
    desc = L["Recommends {spell:1719} below 20% target health, in {spell:2458} (turn on {spell:5308} Swap)."],
    width = "full",
    section = SETTINGS_SECTIONS.rotation,
    spell = "recklessness",
}, "protection")

spec:RegisterSetting("wowsims_rend_weave", true, {
    type = "toggle",
    name = L["{spell:772} Weave"],
    desc = L["Swaps to {spell:2457} to keep {spell:772} on a single target outside {spell:5308} range, then back to {spell:2458}."],
    width = "full",
    section = SETTINGS_SECTIONS.rotation,
    spell = "rend",
}, "fury")

-- The maintenance debuffs (tools/wowsims/apl.lua rule 15; the recipes' `maintenance`): a raid's debuffs, off in game
-- (open-world mobs die before they pay off); the harness turns them on for wowsims's raid boss (its own setup, tests/Forever/helpers/harness_settings.lua).
spec:RegisterSetting("maintain_demoralizing_shout", false, {
    type = "toggle",
    name = L["Maintain {spell:1160}"],
    spell = "demoralizing_shout",
    desc = L["Keep {spell:1160} on the target, as a raid tank does. Off: the priority never shows it."],
    width = "full",
}, "protection")

spec:RegisterSetting("maintain_thunder_clap", false, {
    type = "toggle",
    name = L["Maintain {spell:6343}"],
    spell = "thunder_clap",
    desc = L["Keep {spell:6343}'s slow on the target, recasting it only when it is missing (that includes the levels before {spell:12294}). Off: the priority never " .. "shows {spell:6343}."],
    width = "full",
    section = SETTINGS_SECTIONS.rotation,
}, "arms")

-- (L1808, owner "Setting per line") the health thresholds of Protection's defensive lines, wowsims's values (the
-- Healthstone's is the shared content's, on every spec)
for _, s in ipairs({
    { key = "last_stand_health", default = 40, ability = "last_stand" },
    { key = "shield_wall_health", default = 35, ability = "shield_wall" },
}) do
    spec:RegisterSetting(s.key, s.default, spec:HealthOption(s.ability), "protection")
end
-- (X4) the defensive racials' thresholds: every pack's low-health line (translator rule 13, Protection Warrior's 50%),
-- every spec, shown to that race alone (L1839 (b), the race its `known` reads)
for _, r in ipairs({ { "stoneform", "dwarf" }, { "shatter_curse", "orc" } }) do
    local option = spec:HealthOption(r[1])
    option.hidden = function()
        return state.race[r[2]] ~= true
    end
    spec:RegisterSetting(r[1] .. "_health", 50, option)
end

-- The four priorities, written by `make packs` (tools/make_pack.lua) from APLs/packs.lua and APLs/*.simc; edit
-- those and run it, never these blocks (tests/Forever/warrior_spec.lua checks they match). Pick one with
-- /hekili priority <name>.
spec:RegisterPack(
    "Protection (wowsims.com)",
    20261204000,
    [[Hekili:TZ16ZTXns()w0hoEKvuOOKL8JuwUkBNS3MRYM1LvU1FJuGCajNtdNz25Hu0vS0F7x3nW8cdWma8HTYU5djwCE0O7FOFHEa6PNp93MEJhlJp9xVyYfV88lMC5KjtMEt2JX8P3eZwChBf8hHSnW))tjrz8fz(rHpD7WhIEi1Ft64frBgHp5JbrmpKAZZ9dY(5WPZ1s40y(IP38L3)5p)Z)9p)dXLuC6nR9984IxJNUOJr7hE62S18NUvETZwgLWVNN80TE8LS8GSNU99F6xE6w4YpDBdIK7Fgo8PN9aljXpk5SQH)mwCq6zscmg(X4)30OWrNcdvclmnaeep4VJWH2p9PBzEErH)NWFCh)X0XpD7pYYy)GgwA4F7N)nGiRZYIt)HZoBLF2685OuCMYJocOjW5SlNp)fx(6l8wU8naz)yuuGx0dHP4yVAvai1amXtHH6Z8mwGpdzEya(rolB9t3(f)01NI3BXDb800q4)aEGfKcm(C(A)qqi8ZGRHZSpDBkplZpCf8grlxcpXJLyik538aNhd3g(RSe)74OyJeGa)e2cFGUa1)qqueC1)sEYJWl9bEskp5obv)P8e(Dm8pcYd5iC9l(RwNncKSFj6HVFnNfGCnmM8Wu)7Xripfi(Jr5a2TikCP)kGe0yMWtxdGbc2FznhMolEBC6qO7ad0hdyPP(lE62aokMFj6lGuUo6bjxViNlWz6xPGwDnsdu(VNN5fH6nX5bOWTGfkzPpUMLSc(x8MVpldGpCwppCfhvTy0vkaOINnoHhZsycTVe()m3pbhE4h8q(gaSzbjCMh8hlryHGAq0fdIadG3p7XXfdjWYzWfsfpbW25BqmBdpGJIZdafsXjAuNcUFuoqt4pMNVCjC9hiyJLNfXKudHoyMhO))GfUkNL4vaCeBuihpaATaTWrGfl0ia(iCbNMmkUjdrAFEG3PiRLLNekmy(XIzxupcFRsobM5laqjGGmenTNSPWEBoofXcVd)nQGsCwLEii0zlwtynO3rQqcK7ZGJlG9(VauigFx5m6s29i29BRZd9qduqHjgabGfc5SeCaIRntEdjqW)gW2q2v3Zdl0cUrsH3NSb)j5UXFdW3GrPuTILH6ucrfeRSKOGaKxsbmmGdeeChHddC7acGkhGI5W6mGyybREEi5nIm8a3rjP4Wu8KWvXPwsZnkgX5gC9IiYVecxP5jLZfpeHsdAcOGmGkmigPAGi4z)CHgwbwKMffNkSWIWRNk0ZW3fmXsGlhgLSHfivGzidqtmOkoac0lTQykJh4NjzBM8YO8d6KOUyMFqaQ4ScMOrmCzgYbNFb6wdaBVcZ3n8e)m0e7EUC2O(ubn6NknY)h(lYIsab8Z5PR1yivAMlanYt6YCKnqNr4yuyBgfg8OedwfenhV5cPVCet3W8rF6(fe5oswa7x4b0PYCAj(juD((cuazF0)6VZxKJyfjXl9d9r(VMNMLjrG(ZhabiqIOsh1iM10Smmsy8iSgd5CpeNi17n(z(RK(Zi1DqrmjjpoJM)ccq)S)MKZUb8vumfKMVAfpf5(y0HNiMIuLHSZ(mygCQGMX(lUJEaCYMvPZjfKS1OYffcMMmOhTs7ydFZCEsB14vKxnYJXs0GbyS1cHg9XKWLMf(OLur0tugeEurqifvpFqanKhoMhBofqwghkAPqXpGZq6)QR(povmfWGmmqJ76EEjPMMFQ0XNhLk1jKo0HmpwvOZgLaWgd1nl0y)N5CmA2hHX7Ejf(R8Kim4NiEnmaZJWB9IjfZOsJeHVsc6iijK)7zLA3N2CEM40Yj6XTheAUGYWGKhwcQ5)aNfJV9swqWCrWYshumHUj8NFkh8xgu6usg2ppjb8WvzPJiYNU)NO0HcxKdX3rk)bA2qOEbEDegmeYhjSEcJc)EbKk0RPahbc0xm)9ytbREUIPmkuIa1MZZGuHcf0pTW4MSi(1p9rGrHKLXlpNIa5jEocDljVpPQaU7f(6kJkjIsuQb(yHejIliu2Lr2u5dzSx9gENI)opSWubf8ubPiViL6bOZ968rPhULm)abuwlvjYgeg3paWAz6GXbSWqIgquArocPKNFqy2WcZzbWB8)GUx)r)uwc4gITcD)L1Wb1dKOGPeqpKW0sOfHMKmFVIXBDe66NtzMdo6qy2d0J8lZEuWW(BYHS2JsWSotZb2XNyYymXFFkNQpuaNaD8eMFCe4QRhqZgLUhGrK0DB45bT)XBIQdESnKgJhDnym(PqHK83GHhzbmDiiDbiZ9)pHxqrUt(OVdqXEvifd(9LaunXfW5hjFuueSnZzzfHTu1LtRhrWxyneWxHbHe5TDQsOUtPhPmpbyzrlEQDcqAS9j9ueGJPq5uoxWIbtIwcS80ByekMoogrqKJVUmv)zsobeGzqkOZwTW76Zp1F514AYMHr(aFsGUZa63ceFMWJWajTMiU3ckl1zKZYbys2XGL1yrQOdezln(Ez6TJ508HxZ3eHVbNGzjpwL)gNhpy4jc5y8Ck8zXDUlecMVv8AnVtE8Objiuee92RfxBg(7z3XJZE6)UfQ8DxFwdcCObftcRkxp4etWLJsJySoWIH(HcdQkjr7XRjXO1ojFwdZcyg1OSzG1BYQdfuTW3Y2MJwjTMLYwYh190o6fahLMZl4vjfqhg8rY7mh8untg546jBfOPiYkn79URvuQPbBb4S57A9(J6H7nO0AqjR0CQLTwDlkngIJg0uM1Zuj1QlsX8wpVs)oL6W5GY8GQkUIdPkK8pDfw58OFDP9dk(A4a8O727a4Sd5riH8zIFolWpn7uS0UxVWdPLC6gIThEhUEPAVgM(iHtETh4HIvaj0cavKHe2w9gaWUDOuVrOlo7bGlKpp9W1VmOYmAGKKXlYaixuLY0AKCM4(vpy5YXQXZ1iQg2u7iu7vKdXGtgwW71KOASEd5C0wTIt3SzwuiwOHnAysamnm4BnbOJ26ih74uJH5MsPWYPgqZKNGrKs5)XwURljwj7IBr4vBBPgWG2bS2RxOI2ZGbV2S4ikG4ooEvuWIHucCyce4ii)wlZIVpEw5ku2A0f47Mmq87X4kc9dVc9jt)gYpj13JF1aponbjxKn62og8AvSWUQbr9bV)IcNJLpYmrj3QZ(XunjE(X5nCIxwhemnZhSkB1dptk(IuJRw2z5R2K9gJv9eI4cRVUC08tNr)UmHIAAnfPtO5ouW7TTrNZhvrjXeOcrKx087xhEtKfaCM4lQ0rAKDfz0ZpfxY(S5Cad6iig5(7K6gIBprX8AKmFLgEWAHDvEWKPIP4cZuSrdmA7yHoWPnh6kwTL7Cnc2i9rhnXMkbESIjDJFCgPhisbc5yEqaoKG7t)uGaqQqTUf83CwkV9uu9yKgNKAh(55acyxapdcv7qC2iswh2RJrTvGUQeRbpNUWbCr93k9Di(Mme9ZdKlbO677iVnpzG89MfVguj6ZxD9b09LtwkxDSEpLfrkI(j(BYdj8KyHqBi6zyHNnm8KALOk0ZONtxMd4xWS97ld3uTzbAKNg9sIin0avuqDXnAWEIVm0SfbS4kyb(Xm8tpvUKELcOmS1JPefXJYb1CDwQpSMQZIsqiuaMjQmVb4SukJvwMNfRu8D9SsX7fviEwcwG4Lrqe9w2oVzItlV1IKporGZcHEgvEzbMgtuR2Lh1lV(TJ1eAMcMYpkpDS8l((2RH5GXBy)EJkF0trhTK9BP592RV4kDLISPtdw2AijyrQ6AiVA5ToPfg4CbhRgtBmdmwVIInGK1(pgkRHZ7U(sWCw4Zlr8jpMLNIoWBKPI8wsF9fF8(YlxoJE(4RWfhQaudeafWaspKUIsnCR1Bzz7iP1QRRm3xlcv9v6iN47ZAOrCkBmfDFmAkDeSF4iOeFtXn2ZEtS10Nfd8KIFvmfnpbhFXUniMuhlvLVAYOEJTj2bfZWp0Qpp9DNBiaNdU3oYH(62owyyj3oeISPCX1C70iONK2YffZkgsS4iyclgCCFAHPg2kxffTu5CKLre6r3soJbXgaegTA93mQaj3z4fPGon2bgC3A2V6eSYRTgxDQETd9PofG4NygqH3WR1LMRnVVohZDLdzFIJt8t3gsA8AE8vHosIEpqEhwn7NgDFyWo6vW2PW5vBYZNFYsnMZgzjvegGHBy2dUU4GwOWxtTZ6IMnqXxHfS0v1ioOvEqDADp1rPRl2MRIxUiTPYKRlqcro2kvwPp1KtsJcIgCstPDOC6UX0ykI6V9QT6UxzyQx486FCvvrBoDFZGx6AnswscpnsYBxsxY1Sev37mUy64cGPfgirUXwNPAbHtCvYTzl40Cv7vBHWk5FyzLm3i3SHZA)GQ7pLYfUI3uctPocqTZOwX6slckvBAZI1vEAYwNVTL2NZwFAgpBwDTnlSAIztH2wnNuiFjzc84FbwuMUAl)mB5w6ufBuUjA30BEj8IHNEOk1sDla51AQixjRkiqnM0lFtCbtUdfwqf9PFVBznmqJec(0KtgnbUTWA9s2KslFD2drjbEdOFxtRUHJGrJCgPAaawayaf8o0iIl(cpraa35JChKgPdEcXNxQ4RVOpQUmC23hncwyQtGyu2A8RpqyXbp30IVrtiSqi6ibvZyc5dq3ZlkJy43A6r7qRrrqnPSOnX1dKa6WeF7KoVg)wJkZ26MxV4kN1bCn7Zgy0XvNqKzUqS7qPOoh9wnpDxLdsVW)Sr)OMJtJ6g43H(z8Qv2TaOsT9gRQrdt9IjAJG8V9rvTg(2EsDpKIkZEIUz6M3QrCOUMcCnCDQSfdiFJunF1o5cbk)WAspbLFnJrLFA(M6uMkcBhQ6kmJnQ7QRlqH7UO13f0rEYMS0T47LQw)hT7KnnvlE)y(9SKT7846yjw7SwCArkDfLv57MRZIShNehTIt6yzAb7)mwqH7rdY3XHtBm02WR9y)D(xD7pvgA4jnlkWY8KhhxT7HAq)YW0VS9(j4yZ3Q560rkg7lVztkfhX6DzUWtv4)(kIouLPoRPPnLzS7nSZxPZfyTLExQXt5yqBPMHqi91mAfCCUhWmBvVsRnyk58wzV3u)wsC4DY9FZEBW01AJ7(Jy1vY4d3lXs7IaQPaS)sTZMIwM68WM(HHmDXHL2XkxmXexxpjXo5ABYYCKtRkzyR4gL87L7p)25ctg1(Z9IVC7mHLC0BFJBg(IS1vonYDRrRZE1KA8G(vJ)kRLow7Hz8Aep9Z4BuwJrpVgnLaOmIgPZMJ1ziBDhuqUReVMW7zyWEBoCo6iboYv9sTDNiCrpyBpia272sHftSATPTHSbYix1X1ZlA1qg3A6vXYLTfVzflXfBNikR3DqtTPwJ33vTziXgGNE6x)jCN(1wpvZ64O(QtV5Eq4H3wPniIlnlL69II(Th8N)k1lgLh44PFy6n1qj8MYUPb9kn2O(tVzrcOzN4ZOwVHD1S45Xrg39Zm(0majTeOAq2dhkzs6vLID40KJs3lSu6eCWbtSWH(slh6ANUG6JV5tGos8RuiEPCOuXcHXXmrlhvRtzKAV0swT6CmvNtT5iR76beENpZ6O48kdGtTbPd(x7ix7v3XZYULhMDK)FTj(V4051b33XH9UJt7TRh3BxNo35Z5ochVX40jR6469VmqIvhbEewoFILwT1obG1rPgGKwEP9rhulFyBO2MNjq3zf)(o48e3OgptX4hZZT(qR)CPV1O3El(8ewFMV1CW0fE7vps9KGPgkRqWeNg7NXYeX92gnu54U3kI8XM)pYNd)ooi(UCs81Fu81sbc9nLUGY5CQfAxM8nrf10eAC(fRNDG0(SHp5Mh339)u5R)OsBvUlOSOMJGIS0oEF)PryPe2KJ74SJR9WJtmVAccQmVsy1(YGOxg3rE09PTopJ)DEi)j8qndHwtMTJPAtAeF7XfAbAQX5vKU2rPDsiSlVbKpuJZRHpAfIU9kAAF0)DLNQLdbYwMc4lRLqlFAhLMhaXj2UytxQ5WU0xber6f)OrJfG4sBJetDuGwSwREoart14lMOzrupCBLwN07t7iGya1qtLcrTpDxByUV(uGTnQG98BhssGAajtqyZwzqlzQrtmGiSAWIDQoe66Vbe17217V(Mjvdq9TgW0BOpyaXa7qnxSiJpDB0ut70uQsrQUz)2Zw925d6fBr5Y2LNv(vn2vrVLrGPMMaXwMCBx1rd6j3F1VrJ9TtHo)wZ91pfiM30AX6R8BYpeardB9dBYNzJwWGZ9GHJvtyO)Dsu3DHbcA21LR0O9mquYuCbnjhSdnuGgPiqJNQx89H8wzDR6D)WmGsDcLXYCH4k)yL7jdaJYLM9d7obnQ9xA7C1KrLs5fDL3zTVsoXMQUvTkJd76EeApPsgdsCSYi5sB)YqMCqj8x07zR0OGDOpTt7PRjXO3O7sqWKPybgSkoONt7Ij6DSVtyc6)dzJNO)P3duNNW6TMPlCKbBq1Ke(QQhD0K(EW9EIdDPP0dmyXTNgd9HD7QZMEN7nL7sTDG8ZzX0InknjMg)AT12Oshnf)bTaOVYMc2SDSiyYCIEhq4WMuoV0uAGMk42bP4AxPMwyFQj7R5aD9DV1o0NEN7DoJD7WODau9UANs19Bh0txBp6QghGCNVYu1nQVrW3vByNWYdvd3Olh9S(3C7eOykt52BW)g(7T6OjSvbbDPxC4WkqC4Ki7wZ4yBlTw3nOD4GsqZhQjxALD9XVpD88y5VxTVFtdvt6Jwx8O)unDVnEqiGAcOT(8jhZo3HnvLrqaIxnx4n15b637w6rd0i3gp5X7Wrp2va0MZUHn4yRQBDLPTGiEYEowGRtUMpM9geBBoiDUcxZNakcGvtI(4aP07I8YSVYDgevnM6n7c56iE5oLr)bcyCqDXYokIoLbJTuKdqw5VunR8Jeq9COpIys3qNwLX9)53kTQdrFi5B2A)EPAo79LdG2ZQVggzp6(i2erRkZGxAUeQhYPEnOXHmZa7H1TphAlj2mf1kPJxADg3k9wenvhSRwCIJ94KUSISSjNqsNRBrjfg3YUFYEUYhbR2tY0v7k4k7TU24dffgejDpLXC3LU97Bk8sh)227jZA5Na4v9SNK0mryUUTVYuz8667jOSLB06fQhxJhXINB5Ny4vMYjyt9oKsFY(Xsi2ytBAHedt1pZspiw2)woeEqELRLw6O2zxoisKXp6OH8k7iDU9MRTj7nbxBkOZrQKRMl9PRTdMdtzofGGPVWOPIXBt5X7zVi2tNIzpRMUqSSTgnw1dzCQjYyr7wX6UiZowefbeymQTbJYUxKvxnygle5dvhM5qy4)AZzoCiANmDWI2S8Gr72EU71Ml5XHONZ0Hq1ttNXgPPAfPV22nwN2DKTuUSTZ10tRRH4hJ7GntwrA9FyY05W1uBoaggzyUDCbMm9pBti)zBc5FVAtio5PzV9UqlS2XCVoPDYxLNoll5LJzox2INMScmO1wAW2YAUHnRgBD1gSe5q3yIHGXHptQkBQuczT74g7IxXo8oPoXPAdP4su63UOkso41wTxzPFnoU3LS05qScKR6fwDpE231S05IQy80SR76QlAjWYAhfjxGZY(Ww3UjCkErzBzRFAARxArxARF6zRR36nTTEPQaDJA3NLCaOXR7JTxpNqYwTwVPs(bcDSgZG7VYVZpW)PBh(xIWIGMimSM())d]]
)
spec:RegisterPack(
    "Fury (wowsims.com)",
    20261204001,
    [[Hekili:T3XAtQnYXFl7xWqzhwaV4y7y2QSpFxStDNVuEVu33qiGHfLviPijwYMAl(TNUBnsA0OzeJab7J7Qu5UfPz6xt)AAntFJ7p(3gF1C7y24VnO3G30FqVl61R)4RIVlGn(Qa7z3yFn8hE2RG)5pTo8UTtAVXFtKZQOUZ8x1bhZDU(2Zr4mDTJB8x9gpvjiJcyZgF1V)XV)9V(RF)9layn(QLoZNZsMalAMsm8(TtIxY2oH)SZx4hYULfUDYC2c71UXBN8X)5pVDc84Tt4tFTZ5iYIoFJDyOJF45ZdIo3oWfMmmGUWF19Fh5715vaOdT9ICbIDo83(iQCI2oXE(CFVxa)XnS7I6UDYNTJTFVcsO9V81FdaYY44GO3F(5x7eVC9uKQpxAODaycuQ9ftN(6lE7G5lw8oaS)GVV7C)nEriUV(AxGlbbclcq1Nz2Xl3o53DIwci47Sz34YII8G)pGvB3iGuNYw64bKTtm8mCLA7KiwCSJ31Wm8xSagXDzsjKxVAdJfaVg(R4qNByiJIaGeVH2ZCa4cq)tU((ZtKLWK(elmIfEtcu)X1HSBSX)WDThdfq)SZ1lJ7a8YV6TDIlWQUeccw76gHZ2oogzRRIT9Mb)7O1bb(Hib)RGujWFdkfjI47mV5ay(xrWOikawjcJaz2MLmc02HE4Ien4FhEN7MeU3lJgryLIOKzrCw0gN4zGSmiKbJ6wKT)oOudi7xSD8ITriC1AV540)y4kupYhE0u)OiweNZ89aa5ho3XZg1WyESvOWzHJhSabyZbxS(X)lB26yyG2akI8rGG)LdWeOs16i7POSaX3kMlJXHDS)6RxIip2o8Awmk2ISVLjaps3EkZ1FZ2jd6Lr(FCQpoS3WFcmV)ZA2A4j)aiTUnDEXB8tiyhKZZqoYoBN8fwOVZSufc(maMfHohCZjjiUOsqfGrOV)k(qTjlihAL5kx7viuFvI8ZorPe(1VTKlD)bx7aGewWxys4xaUWWI46Xrat2nxHhvAbCtspw6ywYSDr5D8syfDjycLGW8Lhs7RlxpkeenC1gb9KVtpDMnk)dDU(A8z)DWwfS8cD8OHKOcLHrseGRJOflaCW3fdr9NSrnac()Z1RazlkACP1QV6fZcdxhehLWsWYfsEoXSvP2EFMbkCaW)Fj2Ll9xhNp)pZwW8ICULudVkgwxaH(k0sEjyxrs01HrPC3xiXsumPRUX2jMVgrGkrM1fxmyajaITnOuZ9oKpDq1YVWUXX1Hltcz2aeVZFDyU4gvDaxBtTJ)B5chA8E(XVIwHOf2vjoEwcevxi8qO)ca(JVYEwSJVxuxWmmbkJMsohSIit2xbt3c8AzD9S5J6)kNfJqF1wWOXvt(G2(pkbLxo68zlrfPYaGJMET4HbSwGRyz)cWoO4zLOfM90eGzbHfUwd6Sxh7ZNSb4ei8Wy(WvdVPPALwOQkcKyBxMxCxNvGW7w2CRIJOlZdDKmV1zf4lnap1eOmP2U487OwWObS8LouFfH1ztxVyrxXN2DDG6PgYnTTiVkr0SnybsZsVnOBK8clxNO4xHjQmcgHfP1ScDqMoXdrF7KOL1m6wauIYCvaZIB5FJh42Qf)hbZI)WiEYcrDZgUf3uxeujEASMHoAmeCItrbixM7NQmpUBWlmDoWthh60IcXkHmyAwb(4t2x8LdbdqzefyWAkexaXq6IvWTbwoPbeUVTD4Qi4zmznJI6ljl5x2RvYV7IjA44nS1z8FdgArqgJdBnNrwGZSJqQgm(KFYTdafheFbiACIVlNy6is9bumSNGeEUtYQnWj(tH9TE1Y5orbU23zrzGvLIyIxvrvQ7ptsrPtMKXyT0kqFj9Y9MccCyHZqWbjg4kHYbdZKEHSyaoXIZewnCw5a73dNDsaHItVFPP3I(Hlk4caNeRHmzeailjTxrvWQCPASMw609GTsm9olEkXFyu)wCmAfS0oI1IuWbgbCTIHcADgUtGmW5ezr)ooCnJI8aAMCqnQFnDLFPbUYPuNTSX9LGtm3lRWloB0l8aH5lmkeKXYljgUn3UueXqOdaYFy49kjRrVyfFdwVOLQjhYW3dRaVUGHSCccsAt9614AgCDtoAX9vczhlg6xzwgZMBft7va2HWohS86y7QxiLvS60QTu6A5z)H(Nt4inPW1sAQ33EhcKoD6upoceElW9IPNZe1fkXC7gzGSMxGcfzUEF7gvBidAZxhIomVxTJJl7dIPDKRkWpZXc5a6uCHZcSEjwzA(Krr(q6IOeN59fg3LTNXRuKQX(Y26GY5dqsuwZ5rN4sP1pwQRIQt8sQzjoIwkfOIJy3IuLJMluv(osS(utUgXl(hePHQ9x5ysfnlVS)XMb1ZpgWotZlrythoqen36ml2hdoSgSFx4pBDuISQjXN(etePe)06LESiJcs3k2P8rc9TYSZZ4uRnm7BHh1kHW6kNHpFxBTpRY3FFsPjKF36GojX9fqhf4VfvJLLoWwaPrs1CbcfTYjohvztIJdXHEdli(YrLg4m)OIQWBslI9HjkFRSO8TjCGR)LVP3JeDzWzIAAAgvtzLAydACAJwUtWiFU6jSLuHX5olpr0xBfei4f4(uLUK3W14k(mihzQMGDYyNufWcmcPe(scn8NZ)MiAKcLlnzJYWKL51(HmR5jfDV7CYGMx)ZcVHx0Z7nS2OC(5deVMzPzvYiux9rp(B6qdZNs4WUUlMgz(3jiVSR1JGOpXiKNy6hvqyhEj)fvobGRzHYfHHiTZkUp5cmy)EYCi8es4teR1gy70lPV0qkOlZrewojEiRxDJAsm3ssHSCDOcza)ESCXOnvJe6kDpAys2EZt3xmqMLx(WhxAb7HU0nPHUh84jWNiHeN8Hqbx82bhgbOqXsBKx(cMiY52Zj6I2oXwlGjIfSozjFHJRl3HAwCKcthDJcjdjPlBFRTJlTvLsVkrnVgqpji114((tIqvSKevLG6bjynELfv(ow5LwrgOf9bxydEU2RACE)Sv(ug4Ax4qSQEbllmEwOAASH2E3mAW9Trxn4Ni2kkGXMdKs2ds3H(OId5V0R7RlQe8hSC00gzeFCLBCF)QlyzFmgvxWsBFRqzRlV5onFfBuJoaS4YlzrsL)sTPeDauWGQWlqRP27dZVZIIkeQRymOMr4Vt8xqdOrqPQ176SxT2L0dZ0ZhmSC5Y2pICNYfDb7R1zmOCbMoAe)E4qRTKKgIeDMI8Gqb)f96Cpi4BNA1KZufDrLPnL8yAsANtwLtfFvMxBftd4Go5HdLWvo4YFHmWYFdcQoDe2UQIcX2ClogNZHGIw5fNuPpLYCsUbkkQnMLnAGjVwMj3YN(9NjMeo5JtXGKJYqVI2aSW4v5hnF9TWlZQXEVo57sfuWk)PP0wMS2gwNSwzKq(ZtrpX45HrWpR9DPV0SsHlVdR2T1lmAfeYUTB)IVcmpQq(16pCAai4EkWZvQ1EK8Ausz7GelsIGszsMZTNk(B3LpP9(K02zzgLs(qQ67eO01aiL06psw8jvTE9tuP)jaBDaxdh0c8XqVNS2nrxOOE7HDmnRO2QKorXVgBXukiEj9RTMz1(oixMIFTxyBKAKE8hNg2HdIx2VxNmbu6qKwPlot5NMSi3ALJxB59R(kGbf)DNl71D4(xeG9ArRC96FoM8NzFcGovSZYu)nP1r)5OuQ8jYol8nyguyF216mMT7JHKManALwkpCy8twwgD2TWH6EKUtJ9(eRrn5M(uTxiGCQ5L0PGKfodYOTksQMUa2bHLHszAl)WsnIK1wyXKuqxQo6m5ty3hCgfJLFSzu8g6qZOIgZDBH1kYqQmBcgqLLhBkvw(nvrLSKl)MzuyYG3n1jnooLj90kPk8M4fz5IWxLU3EC8PebPbCGQrNYhQExYXNA)yNDWn55fjCST4rYlFEUOJasbUQ)qjjYL9F3qPKog96EIuFHd5OSN0kCS9GDGo7Q6GBw(8P(mmIyLNb5(QkKXPAjr4OepcVUWGy4gRa74LZSdHFw0qq50O0TbYbZanYAkMNA8Yd3FWGEs29VUFpneUPuWj3e(1Ymbyclw41YBKSYBkMyP(EIUhv1erQ8cyZ0)UjRsunj0my8eR(ILxYFPMdVzJx2X)uB8eOns6Jp3f0nHG6y8DxRHXvZTev9kHAxjuvIAsbW4RaOhbOxQPQGF39iS3RiMvd87Vrn2fEPqg)P0RFV04UAwOdSjshBS)RCAsv1e2DCm8)Usi3cvmKquz8LzmOI8NaO9Tbgo9Y5WikL2J8NuLafsqVUziO9pDQdjFkvjuLSQX73m1zfRGdBrMtXnYVolLjvUreGjhZNd4U6xNfoHlaAL0aWyzx9te(xOZYn9A6lcTDF)1LVD)ikgQdfIxD)AIgf36FevVXqPLWTPUEiE39daKm(R1GmCYUv11NsC2vNcajM3Qv8JQJ0bXueZIoBZVi(pUUj(iB9onSvYvU)Pih1VNHQnYLVTSxmX2oabAzVJfUXbfShsTMkehQWD8VIl5VzwCibj7wvbbvs7(yqtcMFizj7UTiz9Tbdfu0eBIbLwc4nFacOY(yLaAFbGwU)gOdYLBRbeU05SL)nfvzxuvyjJ1(tN(Uo08hq)oG4pt9Wxz8qnTcbcbY(U3vQSps7rchCtsGegYXoK1C71lxaj9n8pAAAQ6FceXQlIG8jhozFmwjDzsX8(XS9K9bRk53hGMOGrBKXmoUGImYYYXg2flxz3vypiI0plarmYXfe94llsAu1Qs3a(6Ff4nK3Z)euehlhYjfg5TyHcsbt7Pdh1M6WJpzp5VAGUDZiUTt1k4gTb7YBHD3I7gRHp8yvMlNXHUiYY9ecX1HIUru1niAyUxpVwfRkN8rwc55FjXJvypc)Y5MCCqL(C5Y5yXl(aKxkwkuCXgjs5CgooezoPKvjuj6qoDGJdDC86KeNKwjHX9scbHRHLwdlELC2uPJm7RL3mllv2vkicrFoo7pwn2YPqFFWeBOxRplOgLC3vpQiJQgurDpPPtuTCMmhjQw3TIu91ISHVxK1u6uaOKqsxkkfpxPhnHh5uPMDbJMOnyq8UCQcQ2o5PLVZ(2JyLD0)rr4htCIj0Leq5wmX(ZmpjAEgK0qx5so6E4jSlNRX(uX0MKOu3Wnis9eLoI2C32)EUH42OW1ZmVEaBDHUi8pwQ3yAsrdO8aU4bopatc(FHCW)0Pi22kAgk)rEJ9440zpizSPFw1IP02icDJvxo8M(rt01piXL2VsSR9QJMu5O1oq27(bcjlKtI5iX9pOz5UxP2EHUmJuMla(YgPpIyqJLizHtF1tmUHHyyfElbgc)A)q8f78ifR5DQbUD5ZG4b2csm6tkG0TUVRIIq8ntZjXukByTkVqZqmQuViAPIVIsjv9mJYdPvLyKuYa748nWpuFzhoZaFBMKCZqDFTdnLq94jBiQroUMaIRxBpP6(EI27WsLxILM(wSSxxJL8YDCa9(edwomsvTuiNH6dgFk6reMDz53)oJrnpM515Yl8aE7f2Rsjpuo5cztv1IqnxTHh(wQYJnvNtuxvPby7kv4BwpsPAJLR7Xq9jtEycTtqpx5G59MOQBv3NwEyBul7)1HPQw1YrOxTC4wtg34pOfED7eOIJ(LrjocW(ngF4xZkgFbTP9RdVuQfVyypE5aAYlh)U8sd0MxOveDxQh9FPQNRjbB23)sUhWqcrDfZn13M83j65QiSGd9snigsuPBRH73jVD3N9snHl1kiRQZXmMUosz)hl0X)5fsQPVqs696yM1PcJttp5AQd5yUJ0A6cq5)5TfbKUV1Ade(vxTjRSmNfAlrjwakpxV7Xfe95QBWtAxbXOe9tDCjSswdNxLDYSx51xpxqM6bmRNvPM(QB2t7GkL6qwJtVwXPN17AivZ7OvfOCtBHwnyp0QoI78oC1UPAfTuRgSNAvN4ujD)QDsXYTyRgOhBPkANwQuOtvvuBEpob7QB5wnDp3Qory1YEN(lCo2dUu1eUsSNl)L9uywRO0Kp5kxH5TVJMSmK1LuZaYZ5sFxXvIQXR89FQVEI0xpvD2NhyHDJiRA0t0qMDwgUKo797SW(nWYv1lkQ97uNU8ttijO4DWU4xI7m7lSBCCD2oP9p5hI98MKWHJ))d]]
)
spec:RegisterPack(
    "Arms (wowsims.com)",
    20261204002,
    [[Hekili:T3XAZTTnYFl(dNI0Kez5hknj1kZK20En30xtCNPFt00Iqw4mfjlFyv3rJ)TF7cascccqcsj5gNE3mNRij4I99UyjwK5Nm)3MFPNBkz(pF6KtF1jNo58jtoD(LP3hrMFzK7IBDVb(rG7A4VVpEDYdxnCt4Me66KXlcxpchZ9(HUEiCUoJ6N(XG5xRfKjrKfZV83F)N(0h)Lp9wxawZVCf1ZJWFbsYcTZWBF4Q0vKhUsCVJxggtUJe)WvEKLUz(PpC17)1F8HRGBd)I)6z0JXjl54nUXX0W4J9Iso2nYh(dmGXWVg)Ftcdg9ca0XUbj(aY6b)oeNkkabxpVWGNb)4wY9jJF4Qp4M6(wnOWWF6J)gaKvPPrjV94JVHMUk7AeRpwzOJaycyQ75xF9zN)6t9wU8nay)2WqFVWnbj4CFZn(avcmescmvFG4MU6HR(DAYkyc(ezXT(KKKa4)dZQRFcGQxtwrda0MMc3dLupCvcjnLgCd8gHlxcJ4(cUesRxUHqIGhd)knMElbjueam2BS7ckaxa6FJFyiC3Vpl(E4L(gsCcj(wou)USyYTU4p8Zciid6hP3SkDeql)sShnWngMXWSuVquAWaUxwWnKWGhUIeqwtX58gcWjiUX(uKf(jcok2q9zuhiIWxojfOiywbq)VPUbP5i7hIDVjmaEcai6DaIFzealjQsWq8CxdAUapimidfH)swAcWBrcL6LumJ3r8F5RMGddN7Li1Ka0xwqQRpjGPwCPV7Au)Y3hKPWl(WvRDPbVCfdcjB444hxhfhEx5WJjRHlrb7kuWNsxZqXyYFKrHNbGgEPFdz8)(kAS)gMKeO5GfeeOUraFmGjAsGBeL5JIMacbr9LHzX4fUXOawWxFb(RWSBwHtskGGiU8jglGzAumnVqq7iATomb(7jtZhPp7AAGqNaXJXSxfvnzmlgvGWJXQ4xXL3igWuDI5tQ7DW9qqUb553qgJYAxp3RzQ5exFu)EDgoHxt4OJpXfV8vt)xFnZsaCnuoueRalRRfdKXCPOMKp9gka0X56sj3sJqt3aWYcGTpW0EjD9AqHfil3yq9lx8FnOILKBRetjl9b(P7Yuct5faV4TIjjmhnik8R39DilHIO0hiljbjugQqcqkd5UzOe7dG8p21N(xCnZvatIR0FpxWwyKWeTae)b31jPC94eUIwqyWl5QLWCc8HS1UbHmDxepwtacd5Sbi3EZkcxOXuiyeW39NKfzP5dbMH3FdOvG8xqdEfiOzc1iF37jXVOY8dp)oAcWtVh1qUJlKJIcdail4CrOBvAk9Vaq8tHXGXsP5h6gnM4LHAY0aqKXaakg5MkmQjdMEA69s2v3Z0Q)iI8XzrL27s8yUtYeMKgMsQBkf5LC3HfaQWR6yeNaSg0)xJU)alrgN5BZIrred8)at7kbhgWfDrfkM5ctTLR6XnubunzfEZWaKVSHBt8dKBb6aumr1Lyq9oNoQR1(15sjCoGXheMMRSaYT1CV1OtLXqm14WLa8NFP7cKetghft4qz2IvOk8lG3Zb0BDUzH3StEbD5mXJNmqeZZzjL47vCfq6GYUdx)V4UCG5WvI(p1MSNp7y3S0qXlBXCcoWItfdxp8UMhoHe7G(eqGWD0oMkCG6uDeJf2v6H2cxFFh(dC8PjPVaZtzgmch0SYr4pvpIK7QQozneZsWPyaojUljJ0ZjnaBym(W7Hw9iap66SLlhlF3Xzr6F1yrKEhwGLe2BBHeTxShmcvXl(iOyTFuNaOKuyvdVLWiL5UFG4IOfPxmtKmuY4IH7iSkLbf3PGZc0NGLGt(v0aYvLUuQtJTdEPx3aWHH5efI3PVWVecAzjOa25Axi1ZcRHO7i5YyUy6DtmOcW)pJ3ariPbthCK46qE(xth4rywdlGq9y8GSi17C3PGkaoFIGm37qZdkmAB(CgDxu5TLX(OS1qOXNGiUz1gpAcgMg8mcrLMD2eMtHkcAtuQgX6gWNGcepDkcrJCRHhXbYyFGoz(u94t7wUFnPBNfnsEklFsZuKLZVefubbKVVcgChDrAy89oXzGY8YWfzjCZe2KfgrcC2egdEZAr1yyvFWBh2IUYO2rIQSGVQzwW(cRgCKcHBTRLQO75DqhCWq2chU4vt2Qm5vysXLz0PoztBuI1MzRbJDwQKJ9kYUCaIka2lwo17MDAhv83j9ulIl(U2Jl6jTOJYSp6OUEf(5jtuzOWDQZ7oIWxSHt0k3esUFX6OZymV8k6C5R6Or1)(jIpcx8uXGPqgD41IlxajRNMbzcHf6A2ZYxC1ZgOLskqZMjazF8wgurCnFzw6NUsfRikjEbYmHfIKRAjELQpcFTk6xRzRrZjHTeT(HQYGtFILl8CqS(wCb2To4KSapijkw1EyrRlZVs6jhn7zWYGjptX6C2jG5wP7pjI4OHvttLPtb6EG9cMZRELIrgYUVhEyh1nk3jMSmMis0slhy2ZWQnHf0rdtO9jdKjIk7jl11V2bMhe30voBOcmIvKhahrui5IzcR68Hm2llM5WEBLX9UHleRax3yF(qtq54thzsqiJILRpKV8U6(lTzHkf(weRntbOy2Da8gxq6t4AsBYRIMdUy)7RUOKyioVtc5pYiiAXy)QW1jwQsUVG7hhKxlPXjPaYVc4BkRfTuRqus5kGyqTNkMhp8VsXKQrGYbM0q9T)Qfc5ApVKPjbfzSwfcvEMTV9WHgF2aD6TvgwUo3OT2cfjTATqsOxR9zmnB4)9221Dhou1NJo9oKZu1r326(chTnFb1Bps4gKL)bFQnzQn6TvurTXPH6lSR6Swl9m63PNsO2D(Ki(ekIiPj1fGkPrEYGAc08R4fWxkHttsK29YiQSeNngEhjokCdj2g)lnkluZRRnxc24mrgvR5jPYdLDeiE7cstyHYMWIBYTnqx3AVFUAIKF9s8sbYBhM7Vgla4TKO03nR2ixeMGbseiF59LqCWKxMM0BVZnoVLgbiAG32JAuMS1anpQwYkSYNUIEXmzsXNUMM(8tMEq9GuQbkTK7HhKuS0pvnPTvPwSsAOhe0Zgh(kEmKx4zHBFvlLYhWJhmAatA7hcV(08FFbSoD1SyAkG)F7HEK5CftBNZORTe1QaznmFB9xFE)w1WRv1zE9ilkxKP4W9qbTI(zZEN6oFh)uPRjoC424kq1T8nlW(EXZBLny(Jb1JYAvA)DY0bA(ws6YDs679KtiLpcEhPiO5Wkpsvz4ZINihQBT7FYJhw(yw5buQ(gyoW11oTZc(wy1dgQWG22Z1OReO0qvNWhvRmnjInjIMkGSFirXnukR0n4ox5zB1)qV8DYYZQMHNV76kbXQy5ie6IhHJL95hUq7ybX)O6(ZgEKOAtdv)0RmWj(GRBhIQq43J2byEepGjuCJC1RzvhYlNm(mZPr3dt0UM5ltl(lUKEzk088DLwpCrobMZuLniwsQYMgfZG8OqnL)zMRQQNVA04bsDU28AuTZ(CyTsmp4XIclDKzGYSXXwHYSgpBT6pA4KNZCj9LJpW6HX6JEsn2rXIhE10T7yOSdeL3MRPJ0sQdoA)S6k(IJ(sZ3Nm)vyII8sfR1dI4CbBhCQihL9gQi2oPC9TNprJcC(v2wtTDf)xrIdPlYndnsg75pATAIYM9JQMetv25mj25RM2d6s1LEb0Ed77fB2J6t)6Suhk2(fK(CRclnSO38fWcIZ(Szi1VU2HQXoVOup8IPa7PtB0XNxFBwY8rBo1IcHA1hwei3CIgkQoxCAXxnsrXzGwfNQWV8jSKUhnOsKl2UKOK)mPpEDYlmrB70JUBZnO(6pQKEIY30V5pPVfsB7Dy2RskmqTGc27qvKQTmHnobX8zt6HeBVlF0rbdLcHUDO6obBR6Ackg9zvvctxXP5f(UrveYOolUpfCKhr)83RRgPnlDeYd5PwDpw1pTZUG26fj1DE3iPyuZ6IP9C3TuWegRSZ4N1sw1gsQ(l6CHhxz7XBCxX3NLDPxLk)Ug7fJsSbuIzBD4fKO0MqPUwOQMrSIPuf3k3BrZy5h4SeBzW64LUVNF5l0(xZxZyfFlFnpH9L81HJLzjI7wplXYIxWcSS(yZXY6pPjSKWBYs7Wq(GBh7ugNaZuUBJyf2XNjGTiaFD6EhG98H8uAbfQB050PUNX3Zh9JC3rQTHT10rIs4j9a0eTkvFYufo27o5nt3QWdH42suxL9uOAOWMI585((SCSU9tz9Tx6tZ1gOtWiV6Gp)LosBk4zyNWdESV1jYnD1c3y4YQ2wAFn2svb0bx6iGPyYdPRo8UGoDIIRMZozIbcZwmChrW9VxJZujsWRb7tJp)sq2KatMYz4aUXItWJ6bjQhU8NzhJeIA8m)BMFPeTJpu0hRWqQRbmpfMdlF96CzatIPq(ju35xEa0a0PcGi8z7heEhX3gui2fncDQearNo)sDUA1j(ZjF5XxLWB0B8E1D8x((JTXHmx(jomq6IflFzjYcVDUHG7IfVuJr1ioawgfTeLod0cnY8EbwgAT30SQTqmofNBAkK7p4oonAATyCQMAj3sQhs72exVPJXP9vDyAPfDoy3NzQA7iJt(xzK9Ywpp2EYvCP4AAJAPxXSftMDSBF13UViz9AdKfVVLFksrVrHIQ09MGL4ezIYUEg1onCyUpzsZt(PtRP4GTFPmgzKlxeIQw7FQT)pzOJQxvvEX0UnZ17Ku9TsQz(vjoYWpv3UkiJ9DjApIbvIuY7W15xYQdoI0icQ63wHb(vtBfk2WG3B0uTgQMreQrguiIZ7HfH02nT2(n1AhZiUPgkrf3KyWsTKTvAkT5aYGBRDQtS7CRyBWaczn2gURXCsm0M2SjWuiT6nkTv8BlcdCi6FBgPykmwrRlBLDy)0yoyn2nJYudN1iLPjx)2OjX19VJVBOLVzzwRgsmNaQSAPDJiyZJPf9P2iY8Qg4WpcjLRBaceZbKEs0q4weIyKLCMkRvgznQHcBJ10yNI3dKOyb(iYOgsRU2tfgLLtxzj3ztIASPs)J5nlEfUGTDN(bV90ziVTrpu)cC64LwTLiSDFhPTHOyOSA8i8XHBeYMgBD95hGQyz4ZwUl9O(EOj13XUuFF1M6pQ9PowMesuzHDvvLRwipfpI60208L71(P7l)29D6J33GXvEPMkZPvVsSj7AWFLC)JWiFEED5DysfJBLMuHn9Msv6qzpzTwLzhJ9uZPbVJQzvzY7OAd2xjnYfT1A9DEFaZlMVAgtv9d6QT56LrS9A)e13gkQdDu0JxB0V36J(U5sYT6UtQTTNK97pPoVbLoqU5KLW18XPvh1Y9HNDj0kvYMD3b5zQlKqcPBuHNBO42Zo53okvdpvUEvNz73XOPS(60wt)X(ma4VL45iN10xWPav6DIZMYh(mtFrhTtPgzM1HJS(OdWI9flNBPU0PwYSPTjQV1V9mRxfufpy7KKSYroadjmvNnJvarxLdSHL0pPOwMlI3QzkAExfi6gdRkYwdvoUTtQagwzQGykT4HoHOLhHb9)mmarWZvtFRNktTiJQFmg8iDogiZXrxqc7Ttz0UXDEr1of9WXue3qF3I2E7IYic1GOfeHV7ATPdODtJiEwVoteSTHGp8DeSf(k4mn14JnSOfUEZt31R0YjGWE8iq4)Vmd7xMHQwvVpxbSsLx2T3UVMJZnxp7oDqm830jXGDCSgcByQs71942HZUHhRdVHNGoRvtl2IW09sVRoVs(ODOLZ2H2JwV35lQzQ35LlSxo4h66j)Wxko6rjGPQtlS7L5196GHWAvb1LzijJveLTDyq05Qa3pKU0JQ5npl7yUajVPMxKYEE)0OUkeZoS7YHeHnuBLMDMr0nvzVd9jiX(sgwNQ(SQMF1bJTFx4pNQ23u7BOcnL(OFhxfS51uj)AO4g7LZXc2KBklS8OzQ7eSNSTnrLy01oIly8c1mKkP6(ECwyHdanNNf9ZLGXnRUHgGXUZEG9tfAQcn7ks1H5KXGXQut44auPA7pgm0Coy04bHr)0omvbv5tRcTAhOnsVpsnS4Bh0RZudKKELPnz4UPW3jcsVKVEGPh5tBdE9jk(NHX5)ZTxRktbrnGTAcEvhzEQESLfya2nUTcvoMty2GwYd0MFrhtQW0I9nfwx7)8GIaYuuLgsoX2CpmTSp74R4HrY8ADeQov928l852jpGf(ykTWLyg7KvEVk1ZHXhqXH9IE8RZFcGMXsLJwgoJvAtb3bUA5rbtfm32ZEM94Hptxy3LhnmTJ1AolA2Jhgn6CKBcR5hBmTIXQNnn7HdNgDHemILshHlv1MpaBWs9Nvn77dRMUejZi5VJuFtB25EEOdGhEn6o9AuC0kIM3fNcMkBS9NSzF5uRxgZeYXBfgbo)F46h(9HX4HYbFaZ)Fd]]
)
spec:RegisterPack(
    "Fury 2H (wowsims.com)",
    20261204001,
    [[Hekili:T3XFZTTT1pl(FuKUKjljBNMKf57sAAxYU20DXDx)prtjbzXzksoskR5D(0N99Epcscccqbkrk741B3ATibE)cVFHhbEDYWj)(KRMBhZM81rdg96HJgC(GbdNCv89bSjxfyp7w7BG)WZEf8p)51H3V96rFE71D34VjYzvu)z(R6HJ7ExF75iSMU2Xn(lEtMQeSrbSztU6p(W3(2x(TV9Ufa8MC1sN5ZzjtGfntlwE32RJxY2En)zNUWpKDhlC71ZzlSx7gV96p8p(LTxdpE71cGyTZPisJoDJDyOJF4PZdIo1oWfaamiRrl7d)O))kY3R3RameA7f5c09C4V9rm6eT9A75Z99Eb8h3YUpQ)2R)KDS97uqjD)1V87aqwghhe9Utp9gN4LRNIe)PsdThatGGTpF60Zo)nJMVyXBbW(J((UZ934fH4(MBCbMfKnSiavFIzhVC71)Ht0sabFJn7wxwuKh8)bSA7gbK6u2shpGSDIHNHlCBVoIfh74Ddmd)flGrCFMWc51R2WybWRH)ko05wgYOiaiPCO9mhaUa0)ORV)8erkmPpYcJyH3Ma1FADi7wB8pCx7Xqb0V4CZY4EaV8BEBV2fyvxcbbRDDJWzBhhJS1vX2EZG)D06Ga)qKG)nqQe4VbLIer8nM3Cam)ZiyuefaReHrGmBZsgbA7qpCrIg8FaVZDtc37LrJiSsruYSiolAJt8mqwgeYGrDhY2Fd0XbK9R2oEX2ieUAT3CC6FiCfQo5dpAQFuelIZz(EaG8dN74zJkAmp2ku4SWXdwGaS5Glw)0)HnBDmmqBafr(iqW)YbycuPADK9uuwG4BfZLX4Wo2F9nlrKhBhEdlgfBr23XeGhPIpL56Vb0XhKr(FyQpoSxZFcmV)9A2A4j)iiTUlDEXB8tiyhKZZqoYoBV(ZSqFNzPke8zamlcDo4MtsqCrLGkaJqF)v8HAtwqo0kZvU2RqO(Qe5NDIsj8RFFjx6(JU2bajSGVWKWVaCHHfX1JJaMSFUcpQ0c4MKES0XSKz7IY74LWk6sWekbH5lpK2xFUEuiiA4Qnc6jFJE6mBu(h6CZn4Z(BGTky5f64rdjrfkdJKiaxhrlwa4GBmgI6pAJAae8)hRxbYwu04sRvFXlMfgUoiokHLGLlK8CIzRsT9(edu4aG)FtSlx6VooF(FITG5f5ChPgEvmSUac9vOL8sWUIKORdJs5UptILOysxDJTtmFnIavImRpUyWasaeBBqPM79iF6GQLFMDRJRdxMeYSbiEV)6WCXnQ6aU2MAh)xZfo0498JFfTcrlSRsC8SeiQ(qKIq)fa8NCL9SyhFVO(GzycugpLCoyfrMSVcMUf41Y6MzZhp8volgtURHrJRM8bT9VxckVC8PZwIksLbahnd6WJeyTaxXY(fGDqXZkrlm7PjaZcclCJg0zVo2NpzdWjq4HX8HRgEtt1kTqvveiX2UmV4(oRaH3DS5wfhrFMh6izENtkWxAaEQjqzsTBX53tTGrdy5lDO(kcRtMUEXI(IpT)6a1tnKBABrEvIOzBWcKMLEBq3i5fwUorXVcZBzmmclsRzf6GmDIhI(2rrlRz0TaOeL5QaMf3Y)wpWTvh(pcMf)(X8KfI6NnClUPUiOs80yndD0yi4eNIcqUm3pvzEC3Gxy6CGNoo0PffIvczW0Sc8XNSV4lhcgGYikWG1uiUaIH0fRG7cSCsdi8qx7WvrWZyYAgf1xswYVCqNKF3ht0WX7IoNW)nyOfbzmErN5mYcCMDes1GXN8tUBeO4G4larJt895etprQpGIH9DiHN7KSAdCI)uyFRxTCUtuGR99wugyvPiM4vvuL6HtKuu6LjzmwlTc0xsVCVPGahw4meCqIbUsOC0fzsVqwmaNyXzcRgoRCGT(HZojGqXPpS007q)WffCbGtI1qMmcaKLK2ROkyvUunwtlD6EWwjMEVfpL43pEyhogTcwAhX6qk4aJaUwXqbDob3jqg4CISOFhhUMrrEantoOgpSMUYV0ax5uQZw24(sWjM7Lv4fNm(fEGW8fgfcYy5Led3LBxkIyi0ba53FXdkjRXVyfFdwVOJQjhYW3dRaNvWqwobbjTPbdACndUUjhT4(kHSJfd9RmlJzZTIP9ka7qyNdwEDSB1lKYkw960vkDT8S)q)ZjCKMu46in1h6UdbsVE9QhhbcVf4EX0ZzI6cLyUDJmqwZlqHImxFOBJQnKbT5RdrhMpO2XXLdbX0oYvf4N5yHCaDkUWzbwVeRmnFYOiFi9ruIZ8HcJ7YUZ4vks1yFzxDq50rijkR58KtCP06hl1vr1jEj1SehrhLcuXrSBrQYrZfQkFhjw)EtUgXl(hePHQ9x5ysfnlVCyBZG65hdyNP5LiSPdhiIM7CMf7Jbhwd2Vl8NTokrw1K4tFIjIuIFA9sBlYOG0TIDk3sOVtMDEgNATHzFh8OojewF5m857AR7jv((hsknH87wh0ljUVa6Oa)DOASS0b2cinsQMlqOOvoX5OkBsCCio0BzbXxoU0aN5hvufEtArSpmr5BKfLVjHdC9V81dEIOldotuttZOAkRudBuJtB0YDcg5ZvpHTKkmo3z5rI(6QGabVapKQ0L8gUgxXNb5it1eSxg7KQawGriLWxsOH)C(3erJuOCPjBugMSmVXpKznpPO79Ntg086Fw4n8IE(GH1gLZpVN41mlnRsgH6QpA7VPdnmFkHd76UyAK5FNG8YUwpcI(eJqEIPFubHD4L8xu5eaUMfkxegI0oP4(KlWGdhiZHWtiHprSwBGTtVK(sdPGUmhry5O4HSE1nQjXChjfYY1HkKb8BB5IrBQgj0v6E0WKS9MNUVyGmlV8HpU0c2JDPBsdDp6PtGprcjo5dHcU4TdomcqHIL2iV8fmrKZTNt0fTDITwatelyDYs(chxxUd1S4ifMo6gfsgssx2(oBhxARkLEvIAEnGEsqQBW99NeHQyjjQkb1dsWA8klQ81w5LwrgOf9bxydEU2RACE)Kv(ug4Ax4qSQEbllmEwOAASH2E3oE0dDrxn4Ni2kkGXMdKs2ds3H(4Id5VmO)zfvc()SC00gzeFCLBCF)QlyzFmgvxWsBFRqzRlV5onFfBuJoaS4YlzrsL)sTPeDauWGQWlqRPU7dZVZIIkeQRymOMr4Vt8xqdOrqPQ176SxTUL0dZ0ZpBq5YLTFe5oLl6c2xRZyq5cm1Ae)E4qRRKKgIeDII8Gqb)pmO3dGGVBQvtotv0fvM2uYJPjPDozvov8vzETvmnGd6Lhoucx5Gl)fYal)niO6L7bf4VJMMLHffRBQWMYqojvaf1WgtQgTNKx6Yet5t)HteZ5MCPPyqYbvOxr73vy8QCBMVCw4LzLuFqV8nLQYqwFvX6AyzX6Krc5ppf9eJNh1a)k23N(sZQ8T8gQYwGuim6eeYUR)WIVcSgQq(155(cozH90JfRuNSLCbusv6GelsIGsPfMZThl(B31cP7(Kb2jz6psEiQQO)kn8bPKwVnYIpPsVRFIk9(ayRhy4FqlWTHEpzCBIUqr92d7mxwrHsjDIIFA1I5hq8s6NonZQ9TqIjf)0TWEc1i94ponOcheVC4GEzcO0HiTsxCMYpnzrUZkhVUYB(8vadk(7ExoO)f7)o63RfTYfF)5yMCMvp)EvSnXu)nPff)5OuQ8XRolAnyguytZ16aJT7ZuKManALwkpPx8JjwgD2VWj0ESUJw9(eRrn5M(uTNU)CQ5L0rAKfodYxTksQMUa2bHLHszAl)KpnMK1wyLHuqxQohm5ty3NcgfJLFgyu8g6eWOIgZDBHf(XqQmBcgqLLhBkvw(nvrLSKBYMzuyYG3n1jnooLj90kPk8A1fz5IWxLU3ECwOebPbCGQrNYhQExYzHA)yNDWn55fjCgS4rYlF4SOZZrbUA4fssKlh(2lKs6G2Fto1x4elk7jTchBpANoZ(QofMLpSPpdJiw5bkEOQYuCSwseoxWJX7(ligU1kWoE5m7q4NfneuonkDBGCWmqJSMI5PgV8W9hmAGKD)zdhOHWnLco6MWNjZeGjSyvulVrYkV2xQQB33z7rvnrKkVa2m9VBUIc9ddQjHMbJVZQEy5L8xQ5Ky2Afv8p1gBrTrXsB(Svq3ecQ24JOwdJRMBjQ6vc1UsOQe1KcGjxbqpcqVuZsb)i6rypvrmRg43FLAAl8sHm5JP3LEPXD1SqhytKo2yFv54KQQjS7Ky4)DLqUfQyiHOY4lZyqf5pbq7RJmC6LZHrukTh5pPkbkKGoRziO9pDQdjFkvjuLSQXBEm1zfRGdBrMtX1RVolLjvUreGjNzNd4I3xNfoHBZzL0aWyz3Jte(NRZYn9o3lcTDFz0LVQ(ikUqhkeVh(1enkUc)iQETHslHRgD9q8UVC)iz8d1GmCYUI01NsC211(hjM3Ov8JQJ0PQueZIoBZVv9pTUw9iB9wnSvY9N)7roA4advBKlFBzVyI9qac0YEhlC9bkypKAnviouHlSFf3yFZS4qcs2TQccQK2DBqtcMFizj7UTiz91rxiOOj2rckTeW7KaeqL9Xkb0HcaTCZkqhKl3JciCPZzl)BkQYUOQWsgR9No9DDc4pGMxaXFM6HVY4HA6RbecK9DVRuzFI2Wdo4oEajmKJDiR5oyqUas6B43AAAQAgceXQlIG8XaozFmwjDqsX8(XS9K9bRk53hHoIGrBKXmoUGImYYYXg2flxzRsypiI0plarmYXfe94llsAu1QsxN96FF2nK3Z)euehlhYjfg59lHcsbtBqdTAhA4PNSN8xns3Uze32PAfCJ2GD5TWUBXDJ19gEQkZLZ4qxez5g8G46qr3iQATdnm3RNxRIvLt(ilH88VKyBf2JWVCUjTdQ0NlxohlElgG8sXsHIl2irkNZq7qK5KswLqLOd50bAh6O9AlehL(cHXngcbHRHLwdlELC2uPJm7RL3mllv2IjicrFoo7pwn2YPqtCWeBOZ0NfuJsU7QHtKrvJQOUN00jQwotMwIQ1DfhvFhhB4l5ynLofakjK0LIsXZvARj8iNk1SLw0e90cI3Ltvq12jpU8D23EeRSJ(pkc)yItmHUKak3Vi2FM57IoHbjn0vUKw3dpHD5Cn2NkM2KeL6UNbrQhP0r0M72(3ane3gfUEM51dyRZ1fH)Ps9gttkAeLhW5pY5bysW)ZLd(NofXEqrZq5pX7shTtB6GKXM(zvlMsBJi0nwD5W7Ghnrl8GexA)kXU2RAnPsR1Bp27M7bjlKtIPL4(h1SC3RuBpxxMrkZfaFzJ0uqmOlrKSWPV6jg39pmScVLadHFTFi(ITrKI18o1a3U8zq8a7Nig9jfq6w33vrri(MPtJykLDrTkVqZqmQuViAPIVIsjv9mJYd5QHBKuYa748nWFH(YoCIb(2mj5Ml091o0uc12t2quJCCnbexVEys1nXeT3HLkVeln9TyzVUglPC5b1itmy5Wiv1sHCUqFW4wOLqy2DJF)77f16uLxVoDYJ4LvyVQC8fY5sOyHvHiuZnzWWRYWZxnL2PfP0aCzLQZnR7LuDTYfX4c9zgEycTJqdu5G59MOeAv30vEC76k7)DBPQ(Usl04voCRjJ7Ih0cVU06R4CCzuwGaSFTXNK1SkRxqBA)AxlL6xlg2WwoGo2s73YwAGE2cTIO7g6O)Zo9CnJwZ(ywYn0fsiQRYSP(2K)OppxfHfCOxQBVqIkD7ZB)ogT7(GuQjCPwbzvTbMj0Dlk7)mEo5pVDrn9TlsVxhZSovyCA6XqtDihZDKwtxak)p8SiG09HtBGWV6k0yL1SSqpgkXcq5H0DpUTNpxDdEuBXhgLOFQJlHvYA48QStM9kV(65cYupGznGk10xDZEAhuPu7UAs6Deo9GBxdPAE7PQaLBA)WQbBiw1rCN3UQ2nvRO)y1GniR6eNkPvwTtkwUFz1anmlvr70sLcTDQIAZ7XXrxD)ZQPBGw1jcRw274F7XXgQLQoQvI9C5ptNcZAffE87UYvyEV4O5Q6yvnZJD3npE2wy7kUFtTwDT)t91wwF9y1MEEKf2nISQrpEcz2zz4s6G0VZc73alxvVOO2VtDAzpnHKGI3b7IFjUZSpZU1X1z71D)z)qSb2KeoCY)7p]]
)

-- (1.0.0 settings) each priority's stable id: the store keeps its setting values under it, so a renamed pack keeps
-- them. Hand-written, never changed.
spec:RegisterPackIDs({
    ["Protection (wowsims.com)"] = "warrior-protection-wowsims",
    ["Fury (wowsims.com)"] = "warrior-fury-wowsims",
    ["Arms (wowsims.com)"] = "warrior-arms-wowsims",
    ["Fury 2H (wowsims.com)"] = "warrior-fury-2h-wowsims",
})

-- The hand-built lists the wowsims.com packs replace (wowsims packs plan, P9): a saved choice of one falls back to the
-- spec's default.
spec:RetirePacks({ "Arms", "Fury", "Protection" })
