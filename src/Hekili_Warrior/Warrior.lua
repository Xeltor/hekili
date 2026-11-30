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
        { key = "arms", name = L["Arms"], tree = 1, icon = 132292, role = "attack", package = "Arms (wowsims.com)" },
        {
            key = "fury",
            name = L["Fury"],
            tree = 2,
            icon = 132347,
            role = "attack",
            package = "Fury (wowsims.com)",
            recoveryDisplay = { upkeep = battleStanceUpkeep },
        },
        {
            key = "protection",
            name = L["Protection"],
            tree = 3,
            icon = 134952,
            role = "tank",
            package = "Protection (wowsims.com)",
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
        if state.prot_pve_target or state.warrior_pvp_interrupt or state.spec.fury and state.warrior_field then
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
            return offensive_cost(talent, 25)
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
    name = L["Sunder Armor"],
    desc = L["None: never uses Sunder Armor. Help: stacks Sunder Armor to 5 on a single target. Maintain: also refreshes it before it runs out."],
    values = { none = L["None"], help = L["Help"], maintain = L["Maintain"] },
    sorting = { "none", "help", "maintain" },
    width = "full",
    section = SETTINGS_SECTIONS.rotation,
    spell = "sunder_armor",
}, "fury", "arms")
spec:RegisterSetting("overpower_weaving", true, {
    type = "toggle",
    name = L["Overpower Weaving"],
    desc = L["Swaps to Battle Stance for Overpower when it becomes usable, then back to Berserker Stance."],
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
    name = L["Use Recklessness"],
    desc = L["Recommends Recklessness when another use still fits in the fight or the fight is about to end, and lines your racial and trinket cooldowns up with it. Only with Stance Dance on."],
    width = "full",
    section = SETTINGS_SECTIONS.rotation,
    spell = "recklessness",
}, "arms")

spec:RegisterSetting("wowsims_stance_dance", false, {
    type = "toggle",
    name = L["Stance Dance"],
    desc = L["Fights from Berserker Stance and swaps to Battle Stance for Overpower and Rend. Off: stays in Battle Stance and swaps to Berserker Stance only for Whirlwind on two or more targets."],
    width = "full",
    section = SETTINGS_SECTIONS.rotation,
}, "arms")

spec:RegisterSetting("wowsims_recklessness", false, {
    type = "toggle",
    name = L["Use Recklessness"],
    desc = L["Recommends Recklessness when another use still fits in the fight or the fight is about to end, and lines your racial and trinket cooldowns up with it."],
    width = "full",
    section = SETTINGS_SECTIONS.rotation,
    spell = "recklessness",
}, "fury")

spec:RegisterSetting("wowsims_rend_weave", true, {
    type = "toggle",
    name = L["Rend Weave"],
    desc = L["Swaps to Battle Stance to keep Rend on a single target outside execute range, then back to Berserker Stance."],
    width = "full",
    section = SETTINGS_SECTIONS.rotation,
    spell = "rend",
}, "fury")

-- The maintenance debuffs (tools/wowsims/apl.lua rule 15; the recipes' `maintenance`): a raid's debuffs, off in game
-- (open-world mobs die before they pay off); the harness turns them on for wowsims's raid boss (its own setup, tests/Forever/helpers/harness_settings.lua).
spec:RegisterSetting("maintain_demoralizing_shout", false, {
    type = "toggle",
    name = L["Maintain Demoralizing Shout"],
    desc = L["Keep Demoralizing Shout on the target, as a raid tank does. Off: the priority never shows it."],
    width = "full",
}, "protection")

spec:RegisterSetting("maintain_thunder_clap", false, {
    type = "toggle",
    name = L["Maintain Thunder Clap"],
    desc = L["Keep Thunder Clap's slow on the target, recasting it only when it is missing (that includes the levels before Mortal Strike). Off: the priority never " .. "shows Thunder Clap."],
    width = "full",
    section = SETTINGS_SECTIONS.rotation,
}, "arms")

-- (L1808, owner "Setting per line") the health thresholds of Protection's defensive lines, wowsims's values (the
-- Healthstone's is the shared content's, on every spec)
for _, s in ipairs({
    { key = "last_stand_health", default = 40, ability = "last_stand" },
    { key = "shield_wall_health", default = 35, ability = "shield_wall" },
    { key = "stoneform_health", default = 50, ability = "stoneform" },
    { key = "shatter_curse_health", default = 50, ability = "shatter_curse" },
}) do
    spec:RegisterSetting(s.key, s.default, spec:HealthOption(s.ability), "protection")
end

-- The three priorities, written by `make packs` (tools/make_pack.lua) from APLs/packs.lua and APLs/*.simc; edit
-- those and run it, never these blocks (tests/Forever/warrior_spec.lua checks they match). Pick one with
-- /hekili priority <name>.
spec:RegisterPack(
    "Protection (wowsims.com)",
    20261128004,
    [[Hekili:T316ZTXns()w0hoEK1QqrjBj7KYYvz7K92Cv2SUKYT(BKcKdi5CA4mZopKIUIL(B)6UbMxyaMbGpS1UB(sS48Or3)6NOhaKPNp93MERhlJp9xVyYfxD(5x82jtE90BZEkMp92y2I7zRG)iKTb(VFojkJViZpk857g(y0JP(BshViAZi8jFkiI5HuBEUFq2phoDUwcNgZxm92V8HBU5N)B38dXLuC6TR9984IxJNUOJr7hE(US18NVtETZwgLWFGN88DE8LS8GSNV7dF(xE(o4YpFxdIK7Fgo8PN9iljXpk5SQH)mwCq6zscmg(X4)30OWrNcdvclmnaeep4VJWH2p957yEErH)NWFCp)P0XpF3pYYy)GgwA4F9N)nGiRZYIt)HZoBLF2685OuCMYJocOjW5S5twozc)1lx82xbK9trrbErpgMIJ9QvbGudWepfgQB4zSaFgY8Wa8JCw26NV7l(PRHFD7JCESF4k4VYs8VNJmCONe2syl8zbWLg(XGOi4Q)58KNGx6J8KuEY9WRb)4NYt43ZW)iipKJc6V4VAD2iGN(LOh)U1CwaoEaGXdt9FahH8uG4pfLds9IOWL(RasqJzcpDnigim9L1Cqru82iqk06Wa9PawAQ)INVlGNbx)lrF557G37rjxViNlqi6xPG9ynsdu(VLN5fHA848au4wWcLS0NwZswb)lEZpKLbM0O(kpCfhnky0vkaOINnoHhZsyc7Me()i3pbhE4h8q(MNG)miHZ8G)yjcleudIUyqeya8(zpnUyibwodUqQ4ja2oFdIzB4bCuCEeOa8Z5C0AaUFuoqt4pMNVCjC9hjyJLNfXKudHUOLlb6)3zHRYzjEfahXgfYXJG9gqlCeyXclcGpcxWjLrXnzis7Zd8ofzTS8KqHP(pwODr7i8Tk5eqZxaGsabzisTNSPWtzoQIyH3J)E(tsoRYoee6SfRjSgS7itibYDdeYbyV)lafIX3vQrxYEaXUFBDEOh6AbgmXaiaSqiNLGdqCnn5TKab)BaBZPO3Yd8WcRGBLu4djBWFsbk83a8n4ojnRyzOnLqubXkljkia5Luadd4abHaj4Wa3oGaOYbOqhwNbedl4VYdP4iKJheijjfhMINeUkQAjl3OyeNBW1lIOikiCLMNuQlEmcLg0fqbzatyqms1arWZEtHfwbwKMffNk8WIWRNkSZW3fCXsGlhgLSHfinGzidqkg0ehab6LwvOY4b(zs2MjVmk)GnjAlM5heGgoRafnIHlZqo48lGBXbW2RW9DdpXpdDXEGl1g1vf0OFQ0j)V7VilkbeWBYtxRXrQ0nxaA(iUSmhzdmyeogf(MrHbpjXGvbrZXBUqgfgX0nmFmASFbrUNKfW)fEaDMmNwIFctNVRafq2hJV(78f5iwrs8s)qFK)RfPzzsey)8rqacKiQmqnIznDldJeopcVXqo3dXjY8EJFM)kz8mYChmetsYJZi9xqagN93KC2TqSIcvqA(Qv8uK7JXaEICkstgYp7gWn4ubnJ9xCp9aOYMvzZjfKS1OXfL8Kug0JwzDSHVzopPTz8kkQgfXyj6Wam2AHqJXys4s3cF0t6g(I7da3dugerurqifnpFuanueoMhBoLkvMhkAPWWpGZq6)Ml)povOcyqTbOZD9iVKut6NkB85rPsBczaDOMHvf2SrjaSXqBZcl2)rohZM9jy8EqsH)cpjct(jYxJ1beH36vtk0OsNerSsc6iijK)7zLw3N2uptCAPIEC7bH0fbPrs5HLGw(pYzX4BVKfemxKSSmaftyBc)5NZH4LbLbLKP9ZtsGiCvE6iI85h(jQqMWf5q(DKYFK0gcZliQJWHHq(iH3tyu43jGuHDnL4iqG(c93tnfS6v5LYOujcuBopdkfkuq)0cNBYJ4x)8NagfkZfV8CkdKN45i0TK8(KPceUxeRRmRKilrPf4tfsKiVGWyxMztLpK5E174Dk(78WcxfuWtfKIIIuAhGb3RZhLr4wY8deqzTsLiFqyC)iaRLLdghWcdjAazPf1iKsr(bHzdlmNfaVX)dgE9h9tzjqyi2km8xwJaupsIcwsa9qcxlHve6sY89kgV1ryOFovtneOdHzpWoYVS6rbd7VjhQ3okbR6mnhyhFIjJXs29PAQ(ybCc0Xt4(XrGRUDaPnkdpaJiz72iYd6)J3enh8yBilgp6AWy8tHcj5VcdpYcy5qq5cqn3)FIOGIAN8XyhGH9Qqkh8hkbOAIlGZprXOOmyBMZYksBPAlNwpJGVWBiGVctcjQB7uLuDNspszDcWeAw8C7cG047t2PiahtPYPAUGPXLeTey5P3YiumDCmIGihFDzP(ZKCciaZGsqNTAH31NFQ)YRXztndZ8bXKaBNb0Vfi(mreHbsAnrCVfuvQZOGLdWISJbpRXIsrhiQwA8dYYBhZj9HxZ3eHVbNGvjpwL)gNhpy4jc5y8Ck9zXDUpesMVv8AnVtE8Objiuee9URfxBg(7z3ZJZE()UfQ8NU(Sge4qdkMewvUEWjMGlhLgXyDGfd9dfMuvsI2JxtIrZDs(Sg0cyf1OSzG1BYQdfuTi2Y2MJwjTMLYwYh1TAhJcGJst9cEvYa0HbFK8oZHivZKzoUEYwbAkYSsAV3FTIrnnylGGn)PwV)OE4EdgTgmYkDNA5Rv3JsJJ4ObnLz9mvsToAuO365v6pOuhbhu0dQM4kbKQqY)iuyvWJ(TL2pO4RraWJEyVdqWoKhHcYNj(5Sa)0StXMYE9cpKws1nKBp8EC(s1EnS8rcN8ApWdfZasyfaMidjST6naGD7qPDJWwC2JaxiFE6HRFzWKz0ajjJxKbqopdRMoTgjNjUF1dwoDSA8CnIQHn1oc1Ef5qm4KHf8EnjQgR3qohTvR40nBMffInAyJgMeatdd(wta6OToYXoQAmOBkLclvnGLjpbZiLY)NB5UUKyLSlUfHxT9LAadAhWAVEHjApdg8AZIJOeI744vrblgsjWHfqGJG8RKml(H4zLZqzRXqGVFYaXVhJZi0p8smMm9BO(KuFp(Ld84KcsojBmSDme1QyIDvdI6d(WffbhlFKzIwUvN9JPEs8YJZBeeVSpiyzMpAv1QhEMu8TKgxnTZYxTj7ng76jKXfMFD5O5NoJ(Dzbf1SAkkNqZDOK3BBJoNpQIscfOcrKx087xhEtKnaCM4lQ0rzKDLz0ZpfNY(S5Cad6ijgf(7K6oIBprX9AKSELgrWAHDvrWKLIPecZuUrdmA7CHoWPnh6kwTv4Cnc2i9zhnXMkjESIjDJFCgPhikbc5yEqaoKq4t)uGaqPqTUf83CwkVTkQEosJkP2PFEjGa2LWZGq1ofNnIK1P96yuBLORQWAiYPlCax0)TYyhIVjdr)8a5uaQ((oYBZtgiFVzXRbtI(IvxFaDF6KLYvhZ3tzsKISFI)MIqcpj2i0gIEg24zddpzwj6c9m650v5a(fmB)(Y0nvlwGg1PrVKitdnqfnuxCJgSN4ldnBralUcwGFmd)0tLtPxPbkdB9ykzr8OAqn3NL6dRP(SOKecfGzIoZBaolLYyLP5zXmfFFpZu8brhINLGniEzeKrVLVZ3pXPP3ArXhNiWzHqpJAVSatJjQv7YJ6Lx)2XAcltbt5hLNow(fFF31Goy8g2V3OZh900rlz)wwEV76lUuxRiBg0GLTgkcwuQUgYR2ERtAHbo3WXQX0g3aJ9ROybizD8JHYE48(RFn4olI5Li(KhZYtXa4nQurElzS(IpEF5Ll1ONp(sCYHka1abqbmGmcPROuJWA92w2okAT66k6(AzOQpthPIVpVHg5PSXv09XOP0rW(HJGs8nfxyp7nXwtFwmisk(vXuS8eC8f72GyYCS0u(YjJ6n3Myfumd)qR(803FUHeCoeE7iN6RB)yHJLC5qiQMYLqZTlJGEsAjxuOvmuyXrWfwm4460clnSvTkkwPsDKLze6X2sQXGCdacJET(BgvGK7m8IuqNf7adHBnhxDc251wJRotV2P(uvbi(j0ak8gETUSCT591fyURAi7tCCIF62rstuZJVj0rs07bY7WRz)SO7dd2XOc2QcNxTipF5jl1yoBKLurAagUGzp42IdAHcFnToRlA2afFfMWsxDJ4G25bv16EAJsxxSmxfVCrztLfxxGeIASv6SsFMjNKgfen4KMs7qP6UHAmfr93D5wD3Rmn1RCE(pUAQOTMUVzWlDTgfljHNgf5TlLl5AvIQRDgxCDCbW0cdKi3yPZunHWjUk52SeCAoR9QLqyL8pSStMBKl2WzTFq11Ns5exXBkHPuhbO2vuR4DPfbLMnTzX6gpnzRZ32Y6ZzVpnJNnZU2MjwnXSRqBVMtkKVKmbE8VatktxVLFHnDlDMInA3eTA6npfEXWtpuLzPUjG8wnDKRKvfeOgt6LVjUGj3HglOI(0V3TQggOrcHyAsLrtGBlmxVKnP00xN9yusG3a631SQBeiy0iNrQgaGfagqbVdnI4sSWteaW9(i3bLr6qKq85Lg(6B6JAidNJ9rJGfU6eigLTg)6dewCWRnT4B0ecteI2sq1CMq(aS98IYig(DME0oSAueutglAlC9ajGoO4Bx05143AurBRtVEXLoBd4A1NnWOJRnHOYCHy3HrrDo6DAE6UAhKEH)fJ9rTaNgTnWVd9l4zRSBjqLw7nMvJgM6vt0Mb5F7ZQAn8T9K6rifDM9eDA6M3QrEOUubUMUovEediFJunF1o5ebk)WAYibLFnJrLFA(M2uMAcBhM6kmJnM7QZlqH7UO13f0rEYMQ07RLV7hhSN9DDNhxh7tANnut7c3txNvv(436CR6Xt)O1Hrh71k4eNXckIXzq(ooCAJH2gEThNOZ)Q7eDyBWI5oDuMx(Q9veDOTgDc9dpPzpmwMN804Qf7udKSI7BV8hCK9DwdP28pB6hx3RSLVsBGUAZrTeRPKX0ApziK7BnJMQdN7bmZw1R0ALysbivwKk1VLehEVCHQS3QQUMez3FTNUQAD4EjwARwUMbW(l12ug8ODOgZHnJ1bLeIdlT0oUyIjUUE1uDY12uo2iNkFFyRyZL87R3F(TZk4h1(7IIVC7sgLC07(E3C8fL1QSTDRgZXA3JCxphprjqh00zZXzHMTUjd149LRzTRPbzggB1MTUHosGiq1jT1UteU4e6ApiaEYELolapaRSJmtV9bGZbkPCMUHRUVu8OFRI(WV(v6SLtUnmN(XP3wBmWBkpJbMEBfMcuiXpJN4ZOJIafgyAgmU2sZsiUFA(klPPaX7NEV2w6vtb0lvZi0TTzSBaTQfVGWYJ9oxiL6soVf)BZSVFzS5NDF3p7KHyDYE4qjtsVQuSd7lAxCjeCWbtSCX7P26KV(4BEVuJe)sfIxkhkRvzrmTzIJ9s9(Da1UYswTAh5uNtTzZx76wDDN391O48gdGtTbPd(x7ix7v3XDLTLBlBK)FRj(VyFM1b33X2wUJ9TSRBCzxvN78o2gHJV3O6KvTXZ(xgiXQnZnclNpXsV2A7LT6OudqslV0EtWPLpSnvBZD3M7SIFFBbCIBuZNP48JtxQ(qRFhwV1y0ElA0U17EznBXAr0E1nhojyQPYkemX(k(fSmrCVTzdv242Dxo5rG)pY7O8o2s5USNY1VPY1sbc9nvUGYo2PfAxofvIkQLj0yN4vV6aP)zJyYn34Q7)(lx)M(1QAxqzrTgbfzPD(((lJWsjSjh3XUGw72GMyE1ceuzEL0Q9vbrVmUJ8O7QTo3T6DUD1j8qTcHwkZ25uTPmIV94cnbn188ksx7S0oje2v3aYhQ551WhTsr3EgnT3e7UYt1QHazltj8LFH6wX0okBdEItSDYMU0ZHDzhYlY0l(rJTipXL2MjM2B8TyTw7EEIMQ5xmrZISE4cKSoP3NnwpXaQPMkfIAFvN2WCF74EB3Y975NvIKa1esMGWMBk)wYuJTJpry1Kf7uFi0Tt9jQ3DO3F97Nuna1)(4tVL6OpXa7qpxSOIpDlzstRzsQtrQHz)2Zw9Uh(7fBr5Y2PNv(zh2vrVLtGPT)pXwMcBxT387P2F1pII9hmaD(rS77KbGyEtZfRV2Vv8rfqAyBCytXmBCyc48PjWX64eO)Ltt3NNae0SRtxPXbnarjt5f0uCWoS14BuIanEQrX3hYBL3TA09dZakTjuglZnIR8JIVNmamkV2CCy3jOrR)sFNlNmQukVOR6oR9zSj2unSQvvCy35GG29CJXKehRksETTFzitbOeXl6DxcAuWo07BN9m0Ky0BCojqWKPCbg8koO744cf9oEckyc6)NYJqH(vVhOZqbRxFIUWrg8bvls4RQD0rt67b37jp0RnvEGbpU90zOpSBxd20RU3uTl1wgUVKftlwTWKyA8R1wB9UD0m8h0cG(k7kyZQ6JGjZf6DaHdBk581Mkd0ud3oinx7s1Yc7ZmzFDhORV7hsb9z35(zaXUTTQoaMExUtL6(Td6PRThNpehGANV0u3nQVsT3vFyNWYd1rhrxb6z9V6ZjqXuLYT35anI3B1EEyRcc6YPkHdZaXH9uRBhReBBz16UdTd7adsFOwCPv(1h)tCIxgt)9Y99BAO6sF0opk6Vut3pqkieqTa0wF(KJ5zqHnDLrqaIxn34nv9a97DR8ObAKBJ7H2Dyt06kaAZMRWgCSv3TU00sqe36nhlW1PqZhZt5cBpMl6CgUM3IseaRwe9XbsP3f5LzFLpJluTyQFSniNhXv7uf9hiGXbZflpBm0zmy8WX4auv(vQvLFKaQxcNigMSn0zvzC9F(TYQ6qCIA8nBUFxPwZEF1aODdRRHr2JZrdBYOvvzWvMBH6Hu1RbnoKvgypSU9LWbSHnQOwfDCL1vCRCkzOP7GDDyD44P1rxErwECDqsNRlrjfg3YZXJ9CMpcwTNIP3Dwy)A8)vg3ymD04)DNzTSp9x1tPCvRHAlAU6Bmvuuxn9xzDXOnurpXVoID42YVdWBm1LXgNLh9j7hlHWQduesmmv)HLU5wEsJCiCZFZx5(XzUVyUEiKCy6bMaeCTjyh1JNKdIA10Nh1uVNTPBW9S0765KlzpBESqSmL)uTLewDMM40HAIfh)hwFQMSJ9mqabo)Ps7CofDDGNyHiFOoXt2ZzPiqgZFD0dXXBshSOnvdpA3wIzVXCHfhIZaLoeQEoeuSrAQMa2BTDFQQDbilLlBpjv65OuzkDmru()49N(hhue)XbfX)EDqr4KZ3E7WrZpYXYroPD9iL7phl5LJzzi2INM8cmy1w6W2YBUHpRgF9I1lr9TQR5pFd4C4ZKMYMMNAw7ZCHDjQyhrNuvCQ(qkHefXTZixG1yjo)f(9(b(pF3W)Ce2PGeXdm9)p]]
)
spec:RegisterPack(
    "Fury (wowsims.com)",
    20261130002,
    [[Hekili:T3r7YTTnYNf)hfPj5KLKJstZe5zsAAVMBAtVjU30)jkkjijEMIKhjL15B8ON9Bxaqsqqakqksz70o3CTwKal2VWUlwID70Ht)9P3S0oMm9lJgm6ndhE1Gbdgn9M47ditVjWEXT2RH)WZEl8p)PDH3Fyw39(7JC2g1FH)2E4yU313EjcN57CCJ)S305kbzuazX0B(Jp81V(5F7RVBfaRP3SXz5scBcKOfkxH3Dyw8gYHz8ND5k)qYDKWdZwswzVZn(WSp8p)LdZGhFygF67CUexSOl3Bhg64hE5YGOlTdCHjddOp8x9)3r(E9Efa6qBVixazxc)TpUuorhMzVCPV3lG)4wY9r9pm7t2X2Vtbk09x)8VdaztCCq07U8Y1oXB2nhX6lLgApaMaMApFWQbdiVE1I3Efa2FW33DP)EViCTxV2fOsGHqIGL6te74nhM9horBGf4RKf36sII8G)pSQ2UraQoNSXXdqBNy4zOK6WSisCSJ3Ayg(RwbJ4(uUesR3SNqcGxd)vCOZTeKqraqzVH2lCa4cq)JU((lz8sysFKegrcVLb1FCxi5wB8pC35rqg0V4SEtCpGw(nVdZCbs1LUab7CDJWzBhhJK1nX2ElG)D0UGa)qeH)nGRe4Vh5IuK4ReVLay(xrWOOyaijcJaE2(nekOTd9qHeDW)b8o39mQ3lfhryLSqSzrPSO9oXlaEzqibg1Diz)vqPgwSF12Xl2gHWn78wIt)dHBr9iF4rZ9JIirCkZ3daKF4shpBudJ4r2ImNvoEGacwnhuy9J)xYIDXWaTHLiYhbc(xoarGkv7ISNJ8cC92sCjeoSJ93TEdU4X2HRjXiBlY(oIa8O62ZjU(7pmB0Gu0)dZ9XH9g(tG59F2r2bp5haU1DjZlEVpdHDqkpDXrY5WSFMe67SirHGpdGyrOZb3skhefQuOcWi03FlFO20DqoujZnU2BrO(kg)ZMPuc)633W5U)GRDaGcR4cgg9cWfgwexpociY(zk8OslS2uUhjzmBi2Ui)oEdir3aBHylyM4HQ91NRhfcSgUAJGEYxPpDHnY)dDwVgF2Fh2Rc78cD8OdHPcLUIuwakhXDSaWbBxeCP)OnQbqH))C3wG3ISgxQS6ZEXKWWDbXrmscexi65et2MS37teqHda()JTVCJ)U4S5)jYkIxKdW07d2zd9x54cwHTxe747f1h0NblnZTJNmNUlZkIQ7)kGtzbB)TwVy5KHVYz1e0ONfmAKTWh0H)rbO8YjxUydkrkca(YmOd3EQ1kK0t)fS6Ge0IjotFkdywG911Awo7DX(8jBWAciEymF4QH38eXRfkZrGeB7s8I77SfyE3rwALFe9jE4oYLDUihDPb4j6sfr1U5NFp1mgnGLl6qbpcRlMVB1Q(IpT)Ua1tnKVhXIU9mIoBdeqAe92GUb7fwUorXVc94pbgHfvRzlAPjzINI(2zrlRz0TaOWS0efdwelcf2l7FRhypOd)hblIF)eUx4O(ct3I93jJlKyVK6nqAXGPzf4JpPURxgemyjJO2WSMdMWWviHDeCxGLtITRh6AhUncEgrM3NxIWyQxpOd739rFIoEJ7Cb)3GQCeeCZ4oljuD8f2riwdQ3Yp5UrGObxVaCzCIVpdz6jI9buZTpdr8mZqLVfIsFk2bPxTCPtuGR99w0GfktrKz3suL6HlKuu6LYzmwlTKLVGEzTXGahs4ceCB837kTKJgNY9cjXaCIfNjinC26ahnbNnZKB(PpSW07q)HlY4c2fgTdcmqaGeweAIQGLz0YynTKP7br9o)ElE0BVFYWo8v0kyJDePdvbhieW4fASTZfyqRPGZjYI(74WDeQTDqZKdQjdROXYRpUXYiAuEw2yi04etf)IV4IjVWdyMVWiJ8gZVKi4U89LIlC)ieYVF8dkrRjVyl)SaVOJQjhsW3dsGRYTrw2fSK20GbnUMbx3KVS4rGGaffDUQ0p(ILwX0WAHGzp6GLLJDlxqkRy1RtxPaIYIVcTpZOinbj1rAQp09imKE96vnkcyERWJnONYe1fkqChFXaEn)S0kIn8HUnQ2qk0wUleny(GAdhxpeythjAqGEwI5Ca0P4mNv4r7Ts18PBkYgsFCjXz(qUXDD3f8KAOASVSRoOC5iefL1CEYXUuU7hZktE1jE2FSehrhLmuXrCCwQYrZzQkFhLT(CJVgXZtf4PHMMQI(KYVT86HTnbQNEmGCMNLnRM2DG4YCNZIyF05Woy)7k)f7Iy8QMC90hyIiM4NKAV2cnYXDl5SOT0Y3jDFEkLATNyFh8OomeRVCe(8tT19IsF)dSd)l)UDb9y(9fwoQJ)o0SySXbociDK0SAaUI26eNTuPtIVgId9wsq81tkmWf(r5vH3NKV1tJv(wzw5BzuGR)1VzWteDzWyIACAbn9Nk1Wg144gvCZwr(C1JyBO5WLBS8mHFDvGGGvGhsu6yVHRXL)zqmY0SU1lLCsuaZriuLWxsxg(Z5PVxdxOyY)AucMUZCTFiXAjl)W9xs3qZZWyU3WtR4dgM9ro98(rJl62qrchB)ZyOHwtWt4q25JAmld2z5XSAie9JFbHfMKUBHd0X(lA2daQMekNZfkQDr(JfNJahoqMcHNq1ROiR1E40ZBadCUKeqxKIORYzXGy1stutUYmEskHPiTtHeGEBllkAJSGHxjhjdJP2BzYXGb0SO4dFCbb2JDMAs8up6PJForejM9j6al62bNgcOqXsRJwUatCX57Nz6I2oXwRGjI5NMjYx546YTFM62i30rVgqSps6Y23z74spzsHxXuZRa0z(KwJhZN5qkFgiklE0tIXASKfv(ARWqljGZ82GZDEox7TnoTFXwFAa3AfC4QQwGL61o1ZmDSH2E3oz0dDrtnBSrvJaczjGkPpi5a5tYpK)2G(xLxj4pzHKP1Zi(4spNE9sdyrBmgLgWcNwlxwQlEwonFwyuJoa2XLLHcwI(s2tjAai3gQCVa3n1Toe)rZbQGRU8(GAgM)rx)CAanYsQsExLJM1TGEyQEoe095IVOZzFL(O9fZNuRH81WGwxjon4j6cfXbHm(xpO3daJVBYUMmIkVjQuTj2JPts7CstuQ4RsTARyAaf0lZDO0ALbUSxidSS3GGQxpHtNQiVRnNWX4yoeu0kkCuLXAmMAC7KSKlLlrJVM)bBfd5on(au8oCGaFvLjXmrvUxMMDCvSp9j1QRHz1Qt6YM98KLKsjzEbWpc99jV0SexlFaPUD1Za6eesUR)W8Vc0UlHN155MaefHNxu(STLRGOUcuLefiXZpp4)XZTq36erZfD7wsavk3HjYagNLKPV7k972vUjgGvpy)tfKdvx7QNmB3GVQ6PEn9kjvGuPu(VvyEpGuKp5BbMYB)EW1B(VfjCQhnSg(JtmZYbXlbMrQf2KHq)Qb6MP8tzYRoBD86kF8QxbeO4V7D9G(JR)zwRLqRy2K)wmwfZsqDVsoiuIfGK0((TixQ4nYn1hhSni3XcR0nG64xsgnM(1YTuE1L437Pu8SFUl17eD3g36y9xn6M8uTxi8mS5L07OhjCbebxzOufnbCeelDjLXTSRYZekV2cZ9Hc8s1f7iBch)ADOyS8l1HI3qVshQWXmZwyQnmeltNGbyzXXMGLfFtzyjHvfrMHHSbFCStACCmt6PLIvyjnfz5IWxLUxnUCpIG0akq1OtOdvVJD5EQh5CeQjlYiHlve3tEXBBe9ckKJQgowIJC9WVFSuqhtUAGi2N7k4jBjTedBpAx3W(QUwHfV9KFd6rS0BiRQdXC2ejcx01jyDxcSHBTcSJ3SWoe(z(nckNgnCBaDWiqJSMJXPgV50ThmAG0((RgoqdIBkgC23cFLmraBHfZtyXt8vALcjMzQh3tnQEjsiBaBt(7tnJive5sN3ZSuHvui(sn3kWgpdz)LIu5ksuvPNB8iJaU4MLwWZI5Q0nh3vltSrPWP3aqpcisP(1a(HtJW26GOFE43FH2Zi4jhy6htkizPXDZIqh4yvo2yRD48e8MjK70y4)DJG3wveKGFk8LPeOIikaO9Lrgo9IE1f5s1iIcvHuGi0vndcv)amoLimufIbtQXBLfvrILZaQiXPOgLRIOKLldraYUNgNq1lxfbNqb7vkoaewAP6HW)1gcFH6fve(MvbYLxXZiAmUcOHtADJwDmX5y1cnImVrN1SSAJwCLfnpLvQXpTQ1yKS(onKfROIFosrV1qTg5mawCBVyDvJq(7LGCURyDUDdC9O82TZvdZLueZMTFdWNHdoocvq3UnWjHnFiAjB1npA9LrJfuZels7csaEXvtbQSjxjGouaOfRFBDqUyzBtxlz7RPo2zFvkv7kkZmUX6(jt)y3s4tOEUP0NP23l1)HMs9MUaYwUpwOFprRb8tUiWPmdzphYAUdgKXGK(kWTMMMQ6dNIS68hiFvjzX9BXA4BIXjJar2eSQGfFeksCJc83mkoNImsYY(gogjxA1JxdKijXY0OtL9liAXxML0OQvfQW3QxIVgs7zFedkfR7SMzLqEoUGP1SERw06p949u7vJK90kBBcpMwvoaO51ZE7xq7pv55MEIo5AExuoK3mIQQDVHPE90AzKQCWhPXJN9TOAl3E01xo2K2zP0hlxgflEtVH4sXCdIcBejLJzODqYmujnZHs4HC4aTdE0Evk)zPu5nUw5fyUgMkkugihnvYit)ERnJyP0QUNIi6JXP(RQX7CYvx7MSh6k9rb1OO7XQb)uSAuj5jKoDkwlhjtlH16kdm11bwdxiyvK7KdOuMKUquYFZeBnMh1OsfRY)AuM)usvoYavNE88sMPF6jmro6)Mb87vmLi05ZVyj0xFI5zrZbGYn0LDKw3GoD1LdTOo5hTjrk1nuakQEMI(qBOA1VNciEQjuEMAKdjlDo0FQKEXKyGgrD7F1JSBFt81)AzF9jtrSS8Bgm)jEJlOD6CbuE8j)XuRpt3y1LtVPg0eD1ak7sxmkyteO14kTw7oO297akVqoiMwI6FudQTwrY(ADrgPmwa8LnsFsWGcNNj40NSeJBicgMq3cGHU(A)Q757Sc5tXDYgC7IxzUtSfly0xqaXBDFgffU4BMMVGXywLYMqZGmQuVO4sjF0KcQ6PBkpLwXGrCjd2hNDE9X6ZYWfgyBZKGBgR7JBOjJPThVHInY(1ew4Q1whkVVoOTOhkTQhA6YEOw19qw2noHcn3aXHrQQfC5mwVZ4MVk8pLohGb3V5QCH3FeVX71kVVJLdnqEJMA2MMRd)5UJr02c(wPNr0wnncZ2lNOjumJbJ1hgwvi5wPHsCY0wtKpQYBcfpUDHIYAdfNCFOOHAefubHUywl5ojzuioiSn(szMM24Cs3618kk09kmS9vCc9VI2Vbw0aDWcQero27IBZkkg(2mCnZ(WmYT3cKj(gDPDmXwJ8x04BvwyodSf69fuwvvRgONsnfJP06kj9)o4n9VQSKMQYsoUvhZ2DQyZPPvpIAxogBivxgQ0zcq5)LBebul6(vxoFknHC564kSDakVWP1Os)(w1m4zTHhyuG3jgUeKKvW4vrJm1ko7QzcYulGPTJh14xvJE6iyPuZ)zAs9HMCjKRaxnRz9KdZnT7a1GThOQWUZAEphhRv0TGAW2fuv8tXASphfJL7Eqnq7dsL3oTyPqt4jV2CnUA1Q7MqnD7eQkEy1sEN)khgBVqQ6VqS9Zf)guk2wl6g7Xn9b1OfjuZ0Tvv07pfjO9yFie1S76LF2)st7OAANRwwsZYMmd6I7NAWOdt1TtxlPRqTbPD(Kz0NC3lPjivQ5F4qTBWdQ8ZKBDCDomR7p5hI9YdM3HP))]]
)
spec:RegisterPack(
    "Arms (wowsims.com)",
    20261130001,
    [[Hekili:T3XAZTTnYFl(dNS0ehzjBR00CrEM0l9UMB6RjUZ0VjAAjilCMIKLpSQ7OX)2VDb4daqasqkjhhF3hQRij4I99UyjwKzJN9BZUAHBcz2pF2OZEZ4XNpA0OXZUk5HqYSRcDNFN7TWp8Dxd)9drRJF86(Bc2etxhpCEW6b4yEWlWDbcNBsPEjFYF2nAbzCiz(SR(9p85p)PF5ZVZfG1SRwrxSGWFbs8CTZW7E86KvKhVo7ENUmiICpj6XRxqw6M6L841F4x)XhVgUn8l(RNspfNS4t34gfrdIoDry8PUHEWFGbme(1W)tCG)Gtaqh56h7bi7c43b4urbi4UyrG)XWpUJ8q8WhV(JUjUVtdk0)N(0Vbazvssy87o90BPjRsVbX6tvg6aaMaM6EZOLJgrUy583Eoa2)rqG3IGn(X4CF7TEavcmesmmvFK4MS6XR)DA8kyc(mz(DEK4yF4)Gz11lgq1BiRO(aAttG7HsQhVoMKKq9VfEJGLlHr8qbxcP1R2qiHWJHFLerVJGekcag7nYDofGla9VZliaU7)mn6b4L(osumj6oou)(0iYDU4p8s9jid6hP3Ukzaql)s0cQVBemJbPjlcqPbd4ls9VLe4)41eFYAkoN3saobXnYJISWptWrXgQhJ6are(YXjafbZka6)f11pjhz)yK7Tb(WtaarVhq8RcbyjqvzmKfURbnxGhe4NIIWFjnjg4TiHsxexmJ3t8E9BgHddN7Li1ed0xQFIRhXNPwCLN7Au)YZdKPWl(41RDP(VEfdcXB444NwhgfCF5WJiRHlrb7kuWNqxZqXiYFKsHNbGgEPFdz8)(kAK3gMKeOz)5eeOUHaF0NjAIHBeM6HIgFcbr9LbPr4fUrOaoJVEc(RG0BxHtscGGiU8zglGzAumnNKr7iAToig(74j5J0JDn1ptNaXJHSxfvnzmlgvGWJXQ4xXL3igWuDI4tQ79W9qqUb553sgIYA3fU3WuZjUEO(96uCcVHWrhpIlE5BM83(7mlbW1q5qrScSSUjBGmMlf1K8O3sbGomxxk(oAiA66dwwaS9aM2RPRxdkSaz5gbQF5I)BavS4CBLikzPhWpDxMqykVa4ZERismZrdIc)69FpYsOik9rYsIFmLHkeFKYqUBkkX(ii)JC9O)fxZCfWK4k9pWfSfgjmrlaXFWDDCcxpoMRO5h4)AUAjmNaFiDTRFat3fXJ1eGWqoRpYT3SIWfAmfcgb89)jzEAs(qGz4d3cAfi)f0GxbcAMqn0Z9bs0jsZp887PXap9bud5EUqommWhGCgNleDRstO)faIFkicmwkn)q3OrKfPOMm1hezmaGIrUPcJAsHPNM8GGD1dmT6pHiFuAyP9UapM7KmMjPHPK6MqrEj3DybGk8QoecoffSeOZzx5ohhB8WWicxjA68vOUWjG0YbuaCUD(IPJpHUCA2Jh1ll4HZskXBrXvUjOJjhUIuXD5aZHln(3vMSxn9u30KGSx2I5e8eeLKnC9W7gUFzsKdACHaH7XAinZtKJ8igMPGQhAZD98C4pWXJgNCcgWFkmchu)0jZXKEej3MVkz1hd36umaNy3LKb65KgGnmgp49qZheGhDt6YLdfV7W0WorrO35Ix8jqxy)ObaqH7omobSgRcf(dhYC91l7IW5jVFAwIbXdfEDNmpRkahgMtyaENUc)siOzkIxHSqNBCHeBkurcVNKZf5mIlhzGjZ)Fd3a(FP(t6Du21b8O7t6TGWurMdbsqVnPHQ35(ZaMmoFzUWEWHM7YzW285m8(WYBlI9HPRbhVFfI4MvBwqJXGaG7cW950ZhXSZKe0MOunI1nGvNcepBccrJCR(hXbYqpGozoAwWN2TCJDHBNgoqCklFs9uKLZVafiHaI3xbdUNopji6bNOuqzEzW80yUzcBYccj(oBcIa)fnOA0)ij3lB73GUYGMrczwW3uplyFHv9osHWT21Im6Erl0b71NLw67FZOTktUetkQmFb1jBsTsSMmBnySZsuz4IICx6HOcG9zjRF50ZAPI)oPNArKNlBoYZcHuAldj3sDDj(54rQmu4ov5Dhr4PY6eUYnMK7xSk6meZ6tsNlpN2Av)7Mi(im18IbtH0CWRZUCEeS8DyTYoyzuMECEQ7h3tlLuGM1taI(4TmOs218K41pDLkwHW6XNJmZvbBYvTYEf5hHVMK(1A2kaCIzlaOBOQi40N628foiwFhU8TghCCQ)ciXxwTeyrRlsqr8jhn9yyrwKJvSoNogm3kD)jqeh1xorqMofO7b2lywL6vkgyiL3o4HDq7OCNiYsyTRRmZbMEmwldSCbAycnpzGmjRUrIsD9j2Z8G4MSYzdndJyLqaWrefIF)0mR68HmCrAeZH9wPXDz)5zRVt3yFvFtq50ZgysqihOOSsBmKSKVLvsphXH0RYt5lvYzb(xqnshnkcGMPsTJoJo1(mgLAbPgNvoWm724QHgucAnw0QGRYMFfVyucH3mm)nN5Ij9OoyTiox5RzKjDQsP2S(UIagmRESMqRjoC4wRZWAvr07OXcI7W4tbX65qAhK)iLGmkMvUeVZbw4CuyWgs0j8efahclPrXjaJCfOYQubGQMpsuVsO9IyrL1UGp8SWr8L)R(mP0JKq2SxRWws(HfwLJa2jd0f0giEDx8aUkmT3p3kfOZ8F3JvKfVGlNoPezkEpveP8bIiX7AqlTpOSWd5Chneqf)fBpQw(7wdu1Gk6jmSFffwjp)1z1RXJUMM8QXtWH3xVHFPo7GT51WyBgsYtiLdqtkSdExP(KGlG(heTB9tvDAos1BsqB7GGEQk27OBQJmzT0tqTf074(Z2K)9b4kjTdVqfZ6n0vcLGbiky8ftTQvs5dy4eOdvyKD2evQWi5IjZPkz0rYhsTCr2zX02AjAtckji3fjITH3VOBHFERQfWBvSaQe7SbA45vWZAQeEhkFrUU(7NoEspnfsxxwRoSphPuY4LpcEhHWK5WkZMRmFZYNigLBT7FYdfw(y2YavQYcO6XDTEwRvUBGx3RVcdABhxlMseudvxaFuLLJhN9PM1Ss39djMDdLYhCl(9VpER(hUi)7HFSCICEURLIUjzALj0ZEeowwzMFV2XcIFnUg6Fuwvf6R(DNyGl7RnTTpQcHFQChG5rwamHIBKREnvEiVE0WZnVaMD1g1IeCzAXVOYTTaamTAPk7WUtXGfhgtSxeVD8O)3m7uvxAvOXdKEAL51O2K9zTANi)PIcl9qzGYSXJ1Ltn7YQrhn9h9kMVMxoo3QgFQl6jvyhfEbEZKT7ymQdeL3KRPgYJ8iTCIEh9eTSg(kuEP57SLlHSHm97GE8rMQPtFjpoB7xj6OoxLxQ6PCWZ6fwA9cN(YSsVmjaIPkU)7Y01O)H5SDmOIwNy4vfd5XLz(CXOwSWyt19ExX)vKOa68C)6gjJ98NXwDjvMdmRMSRm7CQa78nt6aDPMJqb0(w2xq2Ci6VCLQ7jRKy2wMVNBERQPAj5v(aKUDzle(QQBCqw8vZPvwWELFyrsCMtYSLs53F2GIWnkY4EALXYiq5tYcajf5JThike4Wk26GLwE5OAAFC0E7NEvxeQuURkFX(6)G9st(ox2fzOzxHK6Pwgj7DoMLCHiHnmgX8PJ6GeBVlF0rb9fchUTV6(8AR6cglg95YkHjR408Cp3qjHC(UqWrCeDZ3TUupQx6KjpeNA1Dqv30oBdARxKu1ZBTKIrnR3pPJ7DLcMWqLnd(0gwYLHLu1K7YxIleshte3)5g325DzXo615YVRX(tOeBaTC2ohEojmPouQTvVSEeRykvXTYTw0uw0FNLy)OvfV0TbBkFHM3EnAgB2MRrZtyBTgD4yzkHGIQTyzXlybwwDS5yz1Nuhws4DWNDyiFWnJDkJldZuUBTyf2oHXGXiaFD6EhGnHL4uAbfQB050PUNX3ewDJC3rQTmplHnhM4ofw6bOjQmvpEIch7YXF7KTk8qiWUa1jTLcvJvwxqPN7BZYH62oLv3DPVqxDHojN46lE(l(e20WtX(WgCPFNtOBYQ5UrWLYgFAFn2kvb0bRHpGPy6fjRo8(OoBKIVOZhpYaHzlgUJi4(3TY5Qej4wHTTnNDfiBIHjt5eea34XX4bnGa1dx(ZSdXGSk(m77MDLaTJpmR5pHHuvdywcmhw(6v5YaMerHeyOUZU6aObOtfar4Z3pi8oIV1OqSlAe6ujaIoz2v68fRt8Nt(IJxMWR1D9tR)6x(oSTXJnxaNDwv0gtA(cBeLU7Cp72gxccDwvT4aOeu0tvTXcwOTnfHVD9HRCF(It7fTyAPfnRx7NzQAhaJt(etMPLDeSKvQRP9mNErzdkz7yd2QVdBrY6ngilERc)1if9nkuKudtc6UJejk7Att70WH5(T1p3NnPIEd2WJIiKrMCFJnCP2oUeXMVTboXK2nXvBDt99UPzUvjkIO34rk4NcYyFBz2bF2LiLyF8m7kwPPrKgrqv34kmWVzsJqXgg8EJMQ0bZmIqnyGcrCrhShe23Vv24Vw7wgXn1ajQ4MadwOhOTstPj3pgCATtT(CR79zdgqiRX2GD1gd3qFrZMatb0Q2zYwXVTiiWHOHPzKIPGyf9kSv2HDtJ5G1j1mktnywTuMMCJBIMYUU7TyDn9ynJauJiMtasl)y3ic28OgRRidBLo)LVmCh(jcO4cXX0Mnhq6RIoW2IqedSKZiT4tK1OgkSjwtTTMDhqIIvmJiJAiTQApsmklNUYICZMe1ytL(hZ7oBjUGTTd(bVFWziVA0JYOOL10y2ESAk23O4pnDkoJjOgHZuiu1wjxkAX8MAI8wVB6yogptnMvd6WDXyVXStr8qncJXQXj(nB1HUwTzwyo8KA(Cgs06Oen9z41481go2(0rlsxQrLWQDfSjZFJehTSX0BWSuIqBzt601U0XQ20Hb7dDlO3upOdAgjKWYYQRQnRugv5TQrt7vd73SgTE3AOD7AuUFnA1g2WKnBEHbZFQEnU9OfGOJgiuRypOXeg8LKK3LAYUKtKA0nwrhRj7SAvE5k9UDSl4TJs1Wtf9YEUTfew12SZoATDF1QTRSzOSTfrUouE)UnIFkATEB3uX7vdwKDBkDZcuPZQcgLWMssu7u2fbP1PkzDFAyXULKZonvDdJzu04o775rkfNRM3O5VEA2Mo3QAFutb9AQt(zyLP6uO0A)60HTSf)7Ep(Zqq1mm7OTudcPQT5)tuF(lYXr72SGpNXODt1grPHlpCmLSBOVPlBURlrI4c1O)feHN7AT5cO9JJN9SoDMbyBF1E4BSwBDwCHAAh1S(dUEZxNl9OF1MZyBhoIa()lEW(fpuvDPJ9DVv6YI(Z29vsCH56h2QdQGVqNub2XXmhp4ctPAw1vAloBdEQoCd(k0lSP8SRj(BN07QYRep6dA4SpO5WW7D(IT1N1yPhBAnjpjhmcT9Kr4LsGcucA9IrQRgbnSWRUyjy7zNWE9Wt4lvPdUW0IV0UoERxM7t9s2VW0hbitKjseD6qxWA)sQRxsqxvXXqth0cT(Bd1nKUm8U5DAk7iKajVjDyBx1aoyGwuxRR5ShAZbWGnuRuZhZi6A((1h8tNH9LmSkv91vnATTM0pNCUoX296S26T1TJcc28AkPX8GDQBmRxUTfGum(kNsemMLAMKLSLUEIqyHnRMJeIUzfBA7RzQdqQFVijrh7CP7KHMDvV8WC4sWyvQP6uTIL7pXQo0v6KKqZrjrTNLeDt7WuArIh4dA1oY3awD6uPWIS260XsbJKmwq6DsHVveKEjF1GhpXhyf86Bv8VeGZ(FVEjQAklQbvvZjt))srYYK3aSRDBaQCsHWuyTKhOnhGwg43uWatX91(pQKiGmTQq7iE8m1ywL(wuN(ytgVp3AGElCeuAgkWm2jtXovfJdJHAXzwIE8R1F(M6XsLtifoJvyN22cUA5jAIeMB7rOYE8muPnS7Yt4KMXAnhPk7XZufDEBnH18t)KgXy1JyL9WzSIo)2gXsHtIezT5dW2zw)rUY((mxPnHBms(7i1FaAnE8myr3HWIIJ2SqUTXPGPVnW(7e86fsb7586ewMARWq0)a5oQh9XR7)pdIWZwc(aM9Fp]]
)

-- (1.0.0 settings) each priority's stable id: the store keeps its setting values under it, so a renamed pack keeps
-- them. Hand-written, never changed.
spec:RegisterPackIDs({
    ["Protection (wowsims.com)"] = "warrior-protection-wowsims",
    ["Fury (wowsims.com)"] = "warrior-fury-wowsims",
    ["Arms (wowsims.com)"] = "warrior-arms-wowsims",
})

-- The hand-built lists the wowsims.com packs replace (wowsims packs plan, P9): a saved choice of one falls back to the
-- spec's default.
spec:RetirePacks({ "Arms", "Fury", "Protection" })
