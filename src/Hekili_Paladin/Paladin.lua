-- Hekili_Paladin/Paladin.lua
-- The Forever Paladin (Protection, Retribution and an idle Holy, one spec a talent tree: Hekili:NewClass): the Paladin
-- kit with Forever's spell data (ranks, costs, cooldowns, cast times and durations from the Forever DB2 at build
-- 1.60.1.70338, wowdb; a cost percentage there is a fraction of the believed maximum, as the Druid's), the seals as
-- player auras (one at a time: a seal's `now` takes the others down), Twist of Light's Echoes, Swift
-- Judgement, Holy Shield's charges spent by blocks on us (`consumedBy`), Hammer of Wrath through the target health
-- gate, mana under the five-second rule (`fsr`), and the default priorities (the wowsims.com packs, translated from
-- wowsims/forever's APLs by tools/wowsims/; no in-game check yet). Research: the class-completion research §3.
-- Judgement does not consume the seal (wowsims/forever judgement.go and the DB2 tooltip); the in-game checkpoint asks.
-- Talents: the DB2's 44 Classic nodes and the Forever-only ones this file reads; a modifier is rank 1's value x the
-- rank, floored at 0, except where the DB2 holds the full-rank value on rank 1 (Benediction, Holy Conduit: each one's
-- comment).
-- The seven seals (Justice, Light and Wisdom too), Judgement's debuff on the target (modelled from the cast, not
-- refreshed by our hits), Templar's Bulwark and Forbearance, and the own procs the Cooldown Manager follows are
-- registered; the Justice sets' 5-piece bonuses read as set_bonus.
-- Unmodelled: Seal of Fury's absorb (the same spell id as the seal, tagged: no id of its own), the seals' attack
-- speed and per-hit effects, Reckoning's and Vengeance's gains (our own hits and crits are unseen), the Echoes'
-- gains (the belief holds them from the aura read).
-- Credits: Hekili (registration API and pack format; `mainhand_remains` follows Hekili's Classic Warrior profile,
-- origin/classic:Classic/Warrior.lua, as Hekili_Warrior/Warrior.lua has it). wowsims/forever (MIT,
-- ui/specs/paladin/*/apls/*.apl.json and sim/paladin/) is the reference for the priorities and the seal, Echo,
-- Judgement and Holy Shield rules; no code is copied.

local Hekili = Hekili -- State expressions run in the simulation's environment.
local Facade = Hekili.Client
local UnitClassBase, IsSpellUsable = Facade.UnitClassBase, Facade.C_Spell.IsSpellUsable
local L = Hekili:GetLocale("Hekili_Paladin")

if UnitClassBase("player") ~= "PALADIN" then
    return
end

local state = Hekili.State
local min, max = math.min, math.max
local RIGHTEOUS_FURY = { 25780, 407627 } -- 407627: the rune's (D4: registered, inert unless learned)

-- The class kit and one spec a talent tree (ids the core's: Holy 100021, unsupported; Protection 100022, Retribution
-- 100023; the client's one pseudo-spec, 1486, only keys the legacy profile the core migrates). Icons: the DB2 tabs'.
local spec = Hekili:NewClass("PALADIN", {
    specs = {
        { key = "holy", name = L["Holy"], tree = 1, icon = 135920, role = "healer", unsupported = true },
        {
            key = "protection",
            name = L["Protection"],
            tree = 2,
            icon = 135893,
            role = "tank",
            supportsLeveling = true,
            recoveryDisplay = {
                upkeep = { action = "righteous_fury", ranks = RIGHTEOUS_FURY },
                below = 80,
                spells = { holy_light = true, flash_of_light = true },
                selfCast = {
                    holy_light = true,
                    flash_of_light = true,
                    lay_on_hands = true,
                    blessing_of_freedom = true,
                    cleanse = true,
                    purify = true,
                },
                combat = {
                    holy_light = true,
                    flash_of_light = true,
                    lay_on_hands = true,
                    templars_bulwark = true,
                    divine_protection = true,
                    divine_shield = true,
                    healing_potion = true,
                    healthstone = true,
                },
            },
            package = "Protection (wowsims.com)",
            settingsPage = true,
        },
        {
            key = "retribution",
            name = L["Retribution"],
            tree = 3,
            icon = 135873,
            role = "attack",
            package = "Retribution (wowsims.com)",
            movement = true, -- the pack reads toggle.movement: the opener's move reaches the Judgement chain (R5/R12)
            settingsPage = true,
        },
    },
})
if not spec then
    return
end

-- Rank IDs, lowest first (the DB2's), and each rank's mana cost where it is flat.
local SEAL_OF_COMMAND = { 20375, 20915, 20918, 20919, 20920 }
local SEAL_OF_COMMAND_COST = { 65, 110, 140, 180, 210 }
local SEAL_OF_RIGHTEOUSNESS = { 20154, 21084, 20287, 20288, 20289, 20290, 20291, 20292, 20293 }
local SEAL_OF_RIGHTEOUSNESS_COST = { 20, 20, 40, 60, 90, 120, 140, 170, 200 }
local SEAL_OF_THE_CRUSADER = { 21082, 20162, 20305, 20306, 20307, 20308 }
local SEAL_OF_THE_CRUSADER_COST = { 25, 40, 65, 90, 125, 160 }
local SEAL_OF_FURY = { 1311649, 1311656, 20163, 20419, 20421, 20422, 20423 } -- Forever's; ranks 1-2 Forever-only
local SEAL_OF_FURY_COST = { 40, 60, 90, 120, 140, 170, 200 }
-- The other three seals (wowsims's data, the pin's spells_auto_gen: Justice 13% of the base mana, Light and Wisdom flat).
local SEAL_OF_JUSTICE = { 20164 }
local SEAL_OF_JUSTICE_COST = { 0.13 }
local SEAL_OF_LIGHT = { 20165, 20347, 20348, 20349 }
local SEAL_OF_LIGHT_COST = { 110, 140, 180, 210 }
local SEAL_OF_WISDOM = { 20166, 20356, 20357 }
local SEAL_OF_WISDOM_COST = { 135, 170, 200 }
local JUDGEMENT = { 20271 }
local SWIFT_JUDGEMENT = { 1310994 }
local BASE_MANA = 1512 -- a fraction cost is of base mana (wowsims's ExtraClassBaseStats, level 60; Spec.lua)
local HAMMER_OF_WRATH = { 24275, 24274, 24239 }
local HAMMER_OF_WRATH_COST = { 295, 360, 425 }
local HOLY_STRIKE = { 679, 678, 1866, 680, 2495, 5569, 10332, 10333 }
local HOLY_STRIKE_COST = { 5, 9, 12, 14, 16, 17, 19, 20 }
local CONSECRATION = { 26573, 20116, 20922, 20923, 20924 }
local CONSECRATION_COST = { 135, 235, 320, 435, 565 }
-- The Undead/Demon ranks, then the ranks that hit any target (Retribution skill line); the highest known is cast.
local EXORCISM = { 879, 5614, 5615, 10312, 10313, 10314, 415068, 415069, 415070, 415071, 415072, 415073 }
local EXORCISM_ANY = 7 -- 415068's place in EXORCISM: the first rank that hits any target
local UNDEAD_DEMON = { "undead", "demon" }
local ANY_TYPE = { "any" } -- usable_on: a living attackable target of any type
local EXORCISM_COST = { 85, 135, 180, 235, 285, 345, 85, 135, 180, 235, 285, 345 }
local HOLY_SHOCK = { 1311606, 20473, 20929, 20930 } -- rank 1 Forever-only
local HOLY_SHOCK_COST = { 160, 225, 275, 325 }
-- Four ranks, from the owner's in-game tooltips (2026-11-06; in game beats wowsims and the DB2): 100 / 150 / 195 / 240
-- mana, learned at 30 / 40 / 50 / 60. Rank 4 (1239570, build 70755) is in wowsims after our pin (041cd46cec); DB2
-- 70707's three-rank 150 / 195 / 240 ladder at 40 / 50 / 60 lacks it.
local HOLY_SHIELD = { 20925, 20927, 20928, 1239570 }
local HOLY_SHIELD_COST = { 100, 150, 195, 240 }
local RETRIBUTION_AURA = { 7294, 10298, 10299, 10300, 10301 }
-- The other auras (SET-D2: the Assigned aura choice casts them; the ranks of the auras below, wowsims's AURA_SPELLS tops)
local DEVOTION_AURA = { 465, 10290, 643, 10291, 1032, 10292, 10293 }
local CONCENTRATION_AURA = { 19746 }
local FIRE_RESISTANCE_AURA = { 19891, 19899, 19900 }
local FROST_RESISTANCE_AURA = { 19888, 19897, 19898 }
local SHADOW_RESISTANCE_AURA = { 19876, 19895, 19896 }
-- Lane A (coverage; the pin's sim/paladin/spell_data_auto_gen.go ladders, costs and cooldowns from its spells_auto_gen.go).
local HOLY_LIGHT = { 635, 639, 647, 1026, 1042, 3472, 10328, 10329, 25292 }
local HOLY_LIGHT_COST = { 35, 60, 110, 190, 275, 365, 465, 580, 660 }
local FLASH_OF_LIGHT = { 19750, 19939, 19940, 19941, 19942, 19943 }
local FLASH_OF_LIGHT_COST = { 35, 50, 70, 90, 115, 140 }
local LAY_ON_HANDS = { 633, 2800, 10310 }
local LAY_ON_HANDS_MANA = { [633] = 0, [2800] = 250, [10310] = 550 }
local HOLY_WRATH = { 2812, 10318 }
local HOLY_WRATH_COST = { 645, 805 }
local HAMMER_OF_JUSTICE = { 853, 5588, 5589, 10308 }
local HAMMER_OF_JUSTICE_COST = { 30, 50, 75, 100 }
local BLESSING_OF_PROTECTION = { 1022, 5599, 10278 }
local BLESSING_OF_PROTECTION_COST = { 25, 45, 0.07 } -- rank 3 is 7% of base mana
local BLESSING_OF_SACRIFICE = { 6940, 20729 }
local BLESSING_OF_SACRIFICE_COST = { 80, 100 }
local DIVINE_SHIELD = { 642, 1020 }
local DIVINE_SHIELD_COST = { 75, 110 }
local DIVINE_PROTECTION = { 498, 5573 }
local DIVINE_PROTECTION_COST = { 15, 35 }
-- Turn Evil (talent 1328370) overrides the three Turn Undead ranks with its own (1328374, 1328373, 1328372: same costs)
local TURN_UNDEAD = { 2878, 5627, 10326, 1328374, 1328373, 1328372 }
local REPENTANCE = { 20066 }
local TURN_UNDEAD_COST = { 35, 50, 75, 35, 50, 75 }
local LIGHTS_VIGIL = { 1310911, 1311590, 1311595 }
local LIGHTS_VIGIL_COST = { 730, 1000, 1340 }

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

local function byRank(values, ids)
    return values[knownRank(ids)] or values[1]
end

-- Usable now, or only short of mana, by the plain read (Hammer of Wrath's health gate).
local function reactive(ids)
    local r = knownRank(ids)
    if r == 0 then
        return false
    end
    local usable, noMana = IsSpellUsable(ids[r])
    return usable == true or noMana == true
end

-- The seals. Unsealed Wrath's Echoes (hotfix 113554; the talent keeps Twist of Light's 1310735) come from our landed
-- hits, not the seal swap: the `unsealed_wrath` reaction (below) stores them.
local SEALS = {
    "seal_of_command",
    "seal_of_righteousness",
    "seal_of_the_crusader",
    "seal_of_fury",
    "seal_of_justice",
    "seal_of_light",
    "seal_of_wisdom",
}

-- A seal cast's effect (the `now` and the `handler`, two closures so each gets its own environment): the other seal up
-- goes down.
local function sealCast(key)
    return function()
        for i = 1, #SEALS do
            local other = SEALS[i]
            if other ~= key and buff[other].up then
                removeBuff(other)
            end
        end
        applyBuff(key)
    end
end

-- Benediction (20101 aura 108 misc 14, the cost, base -10 on the rank-1 spell only; its class mask covers every cost
-- here but Hammer of Wrath's): 2% less a rank (wowsims's log of the 5/5 build: Seal of Command 151.2 = 210 x 0.8 x 0.9,
-- Holy Strike 18). Written out in each cost: a cost function runs in the state's environment, a helper would not.
-- Holy Conduit (1237268 aura 108 misc 14, base -40 on Consecration's, Hammer of Wrath's and Exorcism's class mask
-- bits; 2 ranks in wowsims's tree): 20% less a rank (wowsims's log of the 2/2 build: Consecration 339 of 565).
local function conduitCost(costs, ids)
    return function()
        return byRank(costs, ids) * (1 - 0.2 * talent.holy_conduit.rank) * (1 - 0.02 * talent.benediction.rank)
    end
end

-- The seals' multiplier (Unsealed Wrath has no cost cut since hotfix 113554), given the caller's `talent` (the state's:
-- a cost function runs in the state's environment, this helper in the file's).
local function sealMult(t)
    return 1 - 0.02 * t.benediction.rank
end

local function sealCost(costs, ids)
    return function()
        local c = byRank(costs, ids)
        return c < 1 and c or c * sealMult(talent) -- a percent of base: its cut is the cost modifier below
    end
end

local function seal(key, ids, costs)
    return {
        id = ids[1],
        copy = rest(ids),
        cast = 0,
        cooldown = 0,
        gcd = "spell",

        spend = sealCost(costs, ids),
        spendType = "mana",

        startsCombat = false,
        known = knows(ids),

        now = sealCast(key),
        handler = sealCast(key),
    }
end

-- A self-buff with no other effect (the auras, Righteous Fury, Divine Favor).
local function selfBuff(key, ids, extra)
    local a = {
        id = ids[1],
        copy = #ids > 1 and rest(ids) or nil,
        cast = 0,
        cooldown = 0,
        gcd = "spell",

        startsCombat = false,
        known = knows(ids),

        now = function()
            applyBuff(key)
        end,
        handler = function()
            applyBuff(key)
        end,
    }
    for k, v in pairs(extra or {}) do
        a[k] = v
    end
    return a
end

-- Reverence (1310899): 15/30% of the spirit regen while casting by rank (wowsims's curve, e5a9cd2a2d: 2 ranks).
local REVERENCE = { 0.15, 0.3 }

-- The five-second rule (C3): spirit and mp5 regen per second, the declared starting point the out-of-combat read and
-- the in-combat calibration replace, as wowsims's a4bb3482df logs measure them at 60. The spirit part is the
-- not-casting rate less the casting one (outside the rule only the not-casting ticks run, each the whole gain):
-- Retribution 32.52 outside = 18.12 spirit + 14.40 casting (the buffs' mp5 in the casting part; no Reverence in its
-- build since a4bb), Protection 0 while casting and 16.5 outside. Forever's Spirit regen is `6.25 + Spirit/8` a second
-- for every class (wowsims mana.go:75-76), not Classic's formula. Holy Shock known (the Holy Shock build, a Retribution
-- spec on its own gear): its own a4bb3482df log, 3.252 a 0.1 s tick outside, 1.984 casting: 32.52 = 12.68 + 19.84
-- casting (Reverence 2/2's 30% of the same 18.12 spirit regen in the casting part). Was 32.52 spirit for both (L2173:
-- 46.92 / 52.36 outside).
-- shortcut: the Holy Shock seed bakes in Reverence 2/2, so at Reverence 0/1 the casting seed reads high until the
-- out-of-combat poll replaces it, upgrade when a build without Reverence 2/2 is shipped (L2175).
-- state.spec: the functions run in the state's environment (the file's `spec` is the class). The core resolves them
-- at the build, before its talent walk, so the Holy Shock build is told by the spellbook (knownRank), not talent.*.
spec:RegisterResource(Enum.PowerType.Mana, nil, nil, {
    fsr = {
        spirit = function()
            if state.spec.retribution and knownRank(HOLY_SHOCK) > 0 then
                return 12.68
            end
            return state.spec.retribution and 18.12 or 16.5
        end,
        mp5 = function()
            if state.spec.retribution and knownRank(HOLY_SHOCK) > 0 then
                return 19.84
            end
            return state.spec.retribution and 14.4 or 0
        end,
        share = function() -- Reverence's rank (the belief reads it after its talent walk), never the spec
            return REVERENCE[talent.reverence.rank] or 0
        end,
    },
    base = BASE_MANA,
    rest = "max", -- mana rests full out of combat
})

-- Talents: { talent tree (1 Holy, 2 Protection, 3 Retribution: the dominant tree picks the spec), rank 1's spell, max
-- rank }: Forever's tree as wowsims/forever's ui/sim/talents/trees/paladin.json lists it (tools/wowsims/talents.lua
-- writes it; tests/Forever/talent_trees_spec.lua checks it and the spec detection over it). A key is Classic's where the
-- talent exists there (code reads `talent.<key>.rank`), else the snake_case of the node's name.
spec:RegisterTalents({
    -- Holy (tree 1)
    spiritual_focus = { 1, 20205, 5 },
    divine_strength = { 1, 20262, 5 },
    healing_light = { 1, 20237, 3 },
    reverence = { 1, 1310899, 2 },
    improved_seals = { 1, 20224, 5 },
    purifying_power = { 1, 429144, 2 },
    divine_favor = { 1, 20216, 1 },
    illumination = { 1, 20210, 5 },
    holy_conduit = { 1, 1237268, 2 },
    divine_precision = { 1, 1310904, 2 },
    infusion_of_light = { 1, 426065, 2 },
    oath_of_light = { 1, 1328548, 1 },
    consecrated_ground = { 1, 1310905, 2 },
    holy_shock = { 1, 1311606, 1 },
    boundless_light = { 1, 1328550, 2 },
    holy_power_talent = { 1, 5923, 5 },
    lights_vigil = { 1, 1310911, 1 },
    -- Protection (tree 2)
    divine_intellect = { 2, 20257, 5 },
    redoubt = { 2, 20127, 5 },
    precision = { 2, 20189, 3 },
    guardians_favor = { 2, 20174, 2 },
    sacred_duty = { 2, 1224697, 2 },
    templars_bulwark = { 2, 1311015, 1 },
    improved_hammer_of_justice = { 2, 20487, 3 },
    shield_specialization = { 2, 20150, 2 },
    toughness = { 2, 20143, 5 },
    swift_judgement = { 2, 1310994, 1 },
    improved_righteous_fury = { 2, 20468, 3 },
    anticipation = { 2, 20096, 5 },
    stoicism = { 2, 1328546, 2 },
    holy_shield = { 2, 20925, 1 },
    reckoning = { 2, 20177, 5 },
    iron_creed = { 2, 1311034, 3 },
    shieldsworn = { 2, 1328544, 1 }, -- hotfix 113554
    -- Retribution (tree 3)
    deflection = { 3, 20060, 5 },
    benediction = { 3, 20101, 5 },
    improved_judgement = { 3, 25956, 2 },
    conviction = { 3, 20117, 3 },
    sanctified_judgement = { 3, 1311074, 3 },
    vindication = { 3, 9452, 3 },
    unyielding_faith = { 3, 9453, 2 },
    seal_of_command = { 3, 20375, 1 },
    pursuit_of_justice = { 3, 26022, 2 },
    eye_for_an_eye = { 3, 9799, 2 },
    sacred_arbiter = { 3, 1311087, 1 },
    two_handed_weapon_specialization = { 3, 20111, 3 },
    turn_evil = { 3, 1328370, 2 },
    repentance = { 3, 20066, 1 },
    vengeance = { 3, 20049, 3 },
    champion_of_the_light = { 3, 1311084, 5 }, -- hotfix 113554 (replaces Instrument of Law)
    twist_of_light = { 3, 1310735, 1 },
})

-- The Justice sets (wowsims item_sets.go; the item ids the pin's db.json ships, four pieces each so far): only the
-- 5-piece bonuses move a recommendation's timing (a hidden aura each, read through set_bonus); the 2- and 4-piece
-- bonuses are stats, nothing the belief models.
-- Benediction's -2% a rank and Purifying Power's -10% a rank on the percent-of-base costs (Seal of Justice, Cleanse,
-- Purify, Judgement, Blessing of Freedom, Righteous Fury): each cost is rounded whole, then cut unrounded (wowsims mana.go
-- newManaCost, then spell.go ApplyCostModifiers; L1793 item 1). The flat costs take theirs in their own function.
spec:RegisterCostMod({
    talent = "benediction",
    pct = { -0.02, -0.04, -0.06, -0.08, -0.1 },
    spells = { 20164, 4987, 1152, 20271, 1044, 25780 },
})
spec:RegisterCostMod({
    talent = "purifying_power",
    pct = { -0.1, -0.2 },
    spells = { 4987, 1152 },
})
spec:RegisterGear("justice_battlegear", 273908, 273909, 273910, 273911)
spec:RegisterGear("justice_armor", 273912, 273913, 273914, 273915)
spec:RegisterGear("justice_battleplate", 273916, 273917, 273918, 273919)
spec:RegisterSetBonus("justice_battlegear_5pc", 1301702)
spec:RegisterSetBonus("justice_armor_5pc", 1301694)
spec:RegisterSetBonus("justice_battleplate_5pc", 1301697)

spec:RegisterAuras({
    justice_battlegear_5pc = { id = 1301702, duration = 3600, max_stack = 1 },
    justice_armor_5pc = { id = 1301694, duration = 3600, max_stack = 1 },
    justice_battleplate_5pc = { id = 1301697, duration = 3600, max_stack = 1 },
    -- The seals are one family (L727): the Cooldown Manager's Seals entry says a seal is up or none is, our last seal
    -- cast says which.
    seal_of_command = { id = 20375, copy = rest(SEAL_OF_COMMAND), duration = 30, max_stack = 1, family = "seals" },
    seal_of_righteousness = {
        id = 20154,
        copy = rest(SEAL_OF_RIGHTEOUSNESS),
        duration = 30,
        max_stack = 1,
        family = "seals",
    },
    seal_of_the_crusader = {
        id = 21082,
        copy = rest(SEAL_OF_THE_CRUSADER),
        duration = 30,
        max_stack = 1,
        family = "seals",
    },
    seal_of_fury = { id = 1311649, copy = rest(SEAL_OF_FURY), duration = 30, max_stack = 1, family = "seals" },
    -- Unsealed Wrath's Echoes (hotfix 113554 rows: 15 s, 3 stacks): each landed white swing stores a stack of the
    -- active seal's; a swing under another seal spends them (the `unsealed_wrath` reaction, below).
    echo_of_command = { id = 1311703, duration = 15, max_stack = 3, reapplies = true },
    echo_of_righteousness = { id = 1311704, duration = 15, max_stack = 3, reapplies = true },
    echo_of_fury = { id = 1311701, duration = 15, max_stack = 3, reapplies = true },
    echo_of_justice = { id = 1311705, duration = 15, max_stack = 3, reapplies = true },
    echo_of_light = { id = 1328198, duration = 15, max_stack = 3, reapplies = true },
    echo_of_wisdom = { id = 1328206, duration = 15, max_stack = 3, reapplies = true },
    seal_of_justice = { id = 20164, duration = 30, max_stack = 1, family = "seals" },
    seal_of_light = { id = 20165, copy = rest(SEAL_OF_LIGHT), duration = 30, max_stack = 1, family = "seals" },
    seal_of_wisdom = { id = 20166, copy = rest(SEAL_OF_WISDOM), duration = 30, max_stack = 1, family = "seals" },
    -- Holy Shield: +30% block for 10 s, 4 charges (DB2 ProcCharges), each block or partial block on us spending one.
    holy_shield = {
        id = 20925,
        copy = rest(HOLY_SHIELD),
        duration = 10,
        max_stack = 4,
        consumedBy = { BLOCK = true, BLOCKED = true },
    },
    righteous_fury = { id = 25780, copy = { 407627 }, duration = 1800, max_stack = 1 },
    -- Post-resurrection legacy buff: actual duration is observed; one minute at its first rank.
    the_quick_and_the_dead = { id = 1262310, duration = 60, max_stack = 1 },
    retribution_aura = { id = 7294, copy = rest(RETRIBUTION_AURA), duration = 3600, max_stack = 1 },
    divine_favor = { id = 20216, duration = 3600, max_stack = 1 },
    -- Consecration's area aura on the target (1280353, DB2: 0.6 s on area enemies, refreshed by each 1 s tick; the one
    -- the client and wowsims's log show; 1310905 "Consecrated Ground" targets the caster): its 8 s and the 0.6 s tail
    -- (wowsims consecration.go), modelled from our cast (target auras are unreadable in combat).
    consecrated_ground = { id = 1280353, duration = 8.6, max_stack = 1 },

    -- Judgement's debuffs on the target (B4; wowsims judgement.go, buffs/paladin.go): 40 s (Justice's 10 s, Fury's taunt
    -- 3 s), refreshed by our landed white swings and Windfury Totem's strike, not by Holy Strike, Seal of Command or the
    -- judgements (wowsims 016f21f4cc, EV-0117; unmodelled: Judgement itself recasts every cooldown).
    judgement_of_the_crusader = {
        id = 20188,
        copy = { 20300, 20301, 20302, 20303, 21183 },
        duration = 40,
        max_stack = 1,
    },
    judgement_of_light = { id = 20185, copy = { 20344, 20345, 20346 }, duration = 40, max_stack = 1 },
    judgement_of_wisdom = { id = 20186, copy = { 20354, 20355 }, duration = 40, max_stack = 1 },
    judgement_of_justice = { id = 20184, duration = 10, max_stack = 1 },
    judgement_of_fury = { id = 20232, duration = 3, max_stack = 1 },
    -- Vindication's debuff on the target (B5, wowsims talents_retribution.go:82-121: -AP, 30 s, a proc: observed only).
    vindication = { id = 440667, duration = 30, max_stack = 1, reapplies = true },

    -- Templar's Bulwark's absorb (B2, 8 s) and the Forbearance it brings (60 s less Sacred Duty's 5 s a rank).
    templars_bulwark = { id = 1311015, duration = 8, max_stack = 1 },
    forbearance = { id = 25771, duration = 60, max_stack = 1 },

    -- Own procs (B3; no priority reads them, the Cooldown Manager follows their presence): Vengeance 5 stacks 30 s, a
    -- landed crit; Redoubt 5 charges 10 s, one a block; Reckoning's stored extra attacks (4, until the next swing).
    vengeance = { id = 20050, duration = 30, max_stack = 5, reapplies = true },
    -- (the Cooldown Manager's items link the talents' own IDs too: 20127, 20177)
    redoubt = {
        reapplies = true, -- L451: it comes back on its own
        id = 20128,
        copy = { 20127 },
        duration = 10,
        max_stack = 5,
        consumedBy = { BLOCK = true, BLOCKED = true },
    },
    reckoning = { id = 1326084, copy = { 20177 }, duration = 3600, max_stack = 4, reapplies = true },
    -- Iron Creed's 6 s (-2/4/6% damage taken, a Holy Strike under Righteous Fury) and Shieldsworn's spell block (6 s, every
    -- Holy Strike with a shield, landed or avoided: wowsims 61607b27d7): modelled from our Holy Strikes, neither has a Cooldown Manager item.
    iron_creed = { id = 1311033, copy = { 440668 }, duration = 6, max_stack = 1 }, -- 440668: the ID the Cooldown Manager links
    shieldsworn_block = { id = 1328551, duration = 6, max_stack = 1 },

    -- The Paladin auras (B6, one up at a time), Consecration's ranks (B7: wowsims registers each rank's dot; the Cooldown
    -- Manager's item links the five and 1280345-1280349 as a self aura: needs in-game check which unit shows it), the
    -- Holy-only auras (B8, Holy is unsupported) and the blessings (item 200215 etc.: our own casts, no priority reads them).
    paladin_autoattacking = { duration = 3600, max_stack = 1 },
    sanctity_aura = { id = 20218, duration = 3600, max_stack = 1 },
    devotion_aura = { id = 465, copy = rest(DEVOTION_AURA), duration = 3600, max_stack = 1 },
    concentration_aura = { id = 19746, duration = 3600, max_stack = 1 },
    fire_resistance_aura = { id = 19891, copy = { 19899, 19900 }, duration = 3600, max_stack = 1 },
    frost_resistance_aura = { id = 19888, copy = { 19897, 19898 }, duration = 3600, max_stack = 1 },
    shadow_resistance_aura = { id = 19876, copy = { 19895, 19896 }, duration = 3600, max_stack = 1 },
    consecration = {
        id = 26573,
        copy = { 20116, 20922, 20923, 20924, 1280345, 1280346, 1280347, 1280348, 1280349 },
        duration = 8,
        max_stack = 1,
    },
    -- L451: wowsims ab0f00e4fc talents_holy.go applyInfusionOfLight: a Holy Shock or Flash of Light crit
    infusion_of_light = { id = 437063, duration = 15, max_stack = 1, reapplies = true },
    lights_vigil = { id = 1310909, copy = { 1311593, 1311597 }, duration = 30, max_stack = 1 },
    lights_vigil_target = { id = 1310910, copy = { 1311594, 1311599 }, duration = 30, max_stack = 1 },
    oath_of_light = { id = 1328548, duration = 300, max_stack = 1 },
    blessing_of_might = {
        id = 19740,
        copy = { 19834, 19835, 19836, 19837, 19838, 25291, 25782, 25916 },
        duration = 300,
        max_stack = 1,
    },
    blessing_of_kings = { id = 20217, copy = { 25898 }, duration = 300, max_stack = 1 },
    blessing_of_wisdom = {
        id = 19742,
        copy = { 19850, 19852, 19853, 19854, 25290, 25894, 25918 },
        duration = 300,
        max_stack = 1,
    },
    blessing_of_salvation = { id = 1038, copy = { 25895 }, duration = 300, max_stack = 1 },
    blessing_of_light = { id = 19977, copy = { 19978, 19979, 25890 }, duration = 300, max_stack = 1 },
    -- The auras the abilities above apply, under the spell IDs the Cooldown Manager links (cdm/paladin.lua). One aura
    -- a Cooldown Manager item: Divine Shield's and Divine Protection's invulnerability is one (the item links both).
    hammer_of_justice = {
        id = 1324513,
        copy = { 1324515, 1324516, 1324517 },
        duration = 6,
        max_stack = 1,
        debuffRetryDelay = 30,
    },
    turn_undead = { id = 1324543, copy = { 1324545, 1324546 }, duration = 20, max_stack = 1 },
    repentance = { id = 1324538, duration = 6, max_stack = 1 },
    blessing_of_freedom = { id = 1044, duration = 10, max_stack = 1 },
    blessing_of_sacrifice = { id = 6940, copy = { 20729 }, duration = 30, max_stack = 1 },
    blessing_of_protection = { id = 1022, copy = { 5599, 10278 }, duration = 10, max_stack = 1 },
    divine_shield = { id = 642, copy = { 1020, 498, 5573 }, duration = 12, max_stack = 1 },
    voice_of_truth = { id = 1310897, duration = 6, max_stack = 1 },
    -- Librams (item_librams.go; item-level, external: the walk reads them where plain).
    -- L451: wowsims ab0f00e4fc item_librams.go Holy Alacrity: every Holy Shock (no handler here writes it)
    holy_alacrity = { id = 449982, duration = 10, max_stack = 1, reapplies = true },
    tenets_of_the_silver_hand = { id = 1302545, duration = 3600, max_stack = 1 },
})

-- Purifying Power's cooldown cut by rank (429144's second curve {-17, -33} %): Exorcism and Holy Wrath.
local PURIFYING_POWER_CD = { [0] = 0, 0.17, 0.33 }

-- Any seal up: Judgement's requirement.
-- Sanctified Judgement (1311074, Forever-only, 3 ranks: a 33/66/100% chance to return 20/40/60%): 60% of the seal's
-- base cost x (2 - its cost multiplier) at 3/3 (tests/Forever/wowsims/paladin_retribution.log:439, Seal of Command
-- up: "Gained 161.280 mana from {SpellID: 1311074}" = 210 x 1.28 x 0.6), counted only at 3/3 (100%). Below it the
-- refund is a random resource proc, never an expected gain (owner L1397, L1851): the reads find one that came, and the
-- belief's `mayGain` keeps its regen pins from learning it as regen, as the Rogue's Relentless Strikes.
-- The fourth field is the judgement debuff the seal puts on the target (none for Command and Righteousness: damage only).
local SEAL_BASE = {
    { "seal_of_command", SEAL_OF_COMMAND_COST, SEAL_OF_COMMAND },
    { "seal_of_righteousness", SEAL_OF_RIGHTEOUSNESS_COST, SEAL_OF_RIGHTEOUSNESS },
    { "seal_of_the_crusader", SEAL_OF_THE_CRUSADER_COST, SEAL_OF_THE_CRUSADER, "judgement_of_the_crusader" },
    { "seal_of_fury", SEAL_OF_FURY_COST, SEAL_OF_FURY, "judgement_of_fury" },
    { "seal_of_justice", SEAL_OF_JUSTICE_COST, SEAL_OF_JUSTICE, "judgement_of_justice" },
    { "seal_of_light", SEAL_OF_LIGHT_COST, SEAL_OF_LIGHT, "judgement_of_light" },
    { "seal_of_wisdom", SEAL_OF_WISDOM_COST, SEAL_OF_WISDOM, "judgement_of_wisdom" },
}
local SJ_CHANCE = { 0.33, 0.66, 1 }
local SJ_REFUND = { 0.2, 0.4, 0.6 }
-- A Judgement's cast effect, Judgement's and Swift Judgement's (the `now` and the `handler`, two closures so each gets
-- its own environment): the seal's judgement debuff, and the refund. `belief`: the `now`'s, the only one that may read
-- the belief's `mayGain` (the sim's state has no such key, as Rogue.lua's relentless).
local function judgementCast(belief)
    return function()
        for i = 1, #SEAL_BASE do
            local s = SEAL_BASE[i]
            if buff[s[1]].up then
                if s[4] then
                    applyDebuff("target", s[4])
                end
                local sj = talent.sanctified_judgement.rank
                if sj > 0 then
                    local cost = byRank(s[2], s[3])
                    -- refund 20/40/60% (the talent's curve, wowsims's spell data); Justice's cost is a fraction
                    local refund = (cost < 1 and cost * BASE_MANA or cost) * (2 - sealMult(talent)) * SJ_REFUND[sj]
                    if SJ_CHANCE[sj] >= 1 then
                        gain(refund, "mana")
                    elseif belief then -- the sim's `handler` books nothing
                        mayGain(refund, "mana")
                    end
                end
                return
            end
        end
    end
end

spec:RegisterStateExpr("seal_up", function()
    return buff.seal_of_command.up
        or buff.seal_of_righteousness.up
        or buff.seal_of_the_crusader.up
        or buff.seal_of_fury.up
        or buff.seal_of_justice.up
        or buff.seal_of_light.up
        or buff.seal_of_wisdom.up
end)

-- Keep single-target recovery on its existing breakable-control policy.
local function noCrowdControl(ranks, auraID, t)
    local count = Facade.DebuffCount(auraID, t)
    return count == 0 or count == nil and knownRank(ranks) == 0
end

local function paladinNoBreakableControl()
    local t = Facade.GetTime()
    return noCrowdControl(TURN_UNDEAD, 1324543, t) and noCrowdControl(REPENTANCE, 1324538, t)
end

-- Holy Strike is a ten-second cooldown before Shieldsworn. Give two real attempts time to land
-- on the same enemy before escalating to Judgement of Fury. Judgement and Swift Judgement both
-- unleash the active seal; classify the real cast from the player's observed seal at cast time.
local recovery
do
    local builders = {}
    for _, ranks in ipairs({ HOLY_STRIKE, EXORCISM, HAMMER_OF_WRATH }) do
        for _, id in ipairs(ranks) do
            builders[id] = true
        end
    end
    local shocks = {}
    for _, id in ipairs(HOLY_SHOCK) do
        shocks[id] = true
    end
    -- Holy Shock shares a cast ID between healing and damage. Only count a named hostile cast
    -- when a heal on the player, a group member, a pet, focus or mouseover cannot explain it.
    local function distinctRecipient(unit, name)
        local exists = Facade.UnitExists(unit)
        if not Facade.issecretvalue(exists) and exists == false or Facade.UnitIsUnit(unit, "target") == true then
            return true
        end
        local recipient = Facade.UnitName(unit)
        return recipient ~= nil and recipient ~= name
    end
    local healTargets = {}
    for _, group in ipairs({ "raid", "party" }) do
        local units = { "player", "pet", "focus", "mouseover" }
        for i = 1, group == "raid" and 40 or 4 do
            units[#units + 1] = group .. i
            units[#units + 1] = group .. "pet" .. i
        end
        healTargets[group] = units
    end
    local function offensiveShock(name)
        if not name or name == "" or name ~= Facade.UnitName("target") then
            return false
        end
        local raid = Facade.IsInRaid()
        if Facade.issecretvalue(raid) or raid == nil then
            return false
        end
        for _, unit in ipairs(healTargets[raid and "raid" or "party"]) do
            if not distinctRecipient(unit, name) then
                return false
            end
        end
        return true
    end
    local function criticalVictim(member)
        local health = Facade.GroupMemberHealthFraction(member)
        return health ~= nil and health > 0 and health <= 0.25
    end

    recovery = Hekili:NewTankRecovery(spec, {
        specKey = "protection",
        window = 15,
        meleeSpell = function()
            return HOLY_STRIKE[knownRank(HOLY_STRIKE)]
        end,
        rangeSpell = function()
            -- Swift itself has a self-only range row. The learned hostile probes cap it at ten yards.
            return JUDGEMENT[knownRank(JUDGEMENT)]
                or knownRank(SWIFT_JUDGEMENT) > 0 and HAMMER_OF_JUSTICE[knownRank(HAMMER_OF_JUSTICE)]
                or HOLY_STRIKE[knownRank(HOLY_STRIKE)]
        end,
        safePack = paladinNoBreakableControl,
        urgentVictim = criticalVictim,
        classifyCast = function(id, name)
            if id == 20271 or id == 1310994 then
                local aura = Facade.C_UnitAuras.GetPlayerAuraBySpellID
                if aura(SEAL_OF_FURY[1]) then
                    return "rescue"
                elseif aura(SEAL_OF_RIGHTEOUSNESS[1]) or aura(SEAL_OF_COMMAND[1]) then
                    return "builder"
                end
            elseif builders[id] or shocks[id] and offensiveShock(name) then
                return "builder"
            end
        end,
    })

    spec:RegisterStateExpr("prot_paladin_loose_target", function()
        local sample = recovery.evidence()
        return sample and sample.loose or false
    end)

    spec:RegisterStateExpr("prot_paladin_recovery_pack", function()
        local sample = recovery.evidence()
        return sample and sample.other or false
    end)

    spec:RegisterStateExpr("prot_paladin_ground_pickup", function()
        local sample = recovery.evidence(true)
        return sample and sample.otherMelee and not sample.criticalOther or false
    end)

    spec:RegisterStateExpr("prot_paladin_loose_melee", function()
        local sample = recovery.evidence()
        return sample and sample.loose and sample.looseMelee or false
    end)

    spec:RegisterStateExpr("prot_paladin_urgent_pickup", function()
        local sample = recovery.evidence()
        return sample and sample.criticalOther or false
    end)

    spec:RegisterStateExpr("prot_paladin_last_resort", function()
        local member = state.prot_paladin_loose_target
        return member
                and debuff.judgement_of_fury.down
                and not Facade.DebuffImmunity("judgement_of_fury", Facade.UnitGUID("target"), Facade.GetTime())
                and (criticalVictim(member) or not state.prot_paladin_urgent_pickup and recovery.lastResort())
            or false
    end)

    local function usableSoon(spell, mana, horizon)
        local action = state.action[spell]
        return action.known and not action.disabled and action.cost <= mana and state.cooldown[spell].remains <= horizon
    end

    local function liveMana()
        return min(state.mana.lo, state.mana.actual_lo or state.mana.lo)
    end

    local function canJudge(mana, horizon)
        return usableSoon("judgement", mana, horizon) or usableSoon("swift_judgement", mana, horizon)
    end

    spec:RegisterStateExpr("prot_paladin_prepare_taunt", function()
        return buff.seal_of_fury.down
            and state.prot_paladin_last_resort
            and canJudge(liveMana() - action.seal_of_fury.cost, gcd.max)
    end)

    spec:RegisterStateExpr("prot_paladin_fury_taunt_ready", function()
        return action.seal_of_fury.known and buff.seal_of_fury.up and state.prot_paladin_last_resort
    end)

    spec:RegisterStateExpr("prot_paladin_judgement_allowed", function()
        -- Fury Judgement also deals Holy damage when the mob is already ours. While off-tanking
        -- (including a boss handoff), damage Judgements are available from a different seal.
        return buff.seal_of_fury.down
            or target.is_dummy
            or state.prot_paladin_last_resort
            or not state.prot_paladin_recovery_pack and recovery.holdingTarget()
    end)

    spec:RegisterStateExpr("prot_paladin_recover_threat", function()
        local sample = recovery.evidence()
        if not sample or not sample.other then
            return false
        end
        local mana, horizon = liveMana(), state.gcd.remains
        if
            sample.otherMelee
            and not sample.criticalOther
            and state.prot_pal_can_consecrate
            and usableSoon("consecration", mana, horizon)
        then
            return false
        end
        if
            sample.criticalOther
            and (
                buff.seal_of_fury.up and canJudge(mana, horizon)
                or usableSoon("seal_of_fury", mana, horizon) and canJudge(mana - action.seal_of_fury.cost, gcd.max)
            )
        then
            return true
        end
        return sample.otherMelee
                and (not sample.criticalOther or sample.criticalMelee)
                and state.weapon.size > 0
                and usableSoon("holy_strike", mana, horizon)
            or usableSoon("holy_shock", mana, horizon)
            or (buff.seal_of_righteousness.up or buff.seal_of_command.up) and canJudge(mana, horizon)
    end)
end

local function plain(value)
    if not Facade.issecretvalue(value) then
        return value
    end
end

local function paladinContext()
    local _, instance = Facade.IsInInstance()
    instance = plain(instance)
    if instance == "none" or instance == "party" or instance == "scenario" or instance == "raid" then
        return instance
    end
end

-- Only the next real action can depend on the player's health. A forecast cannot know how
-- much a heal will restore, whether it crits, or how much damage will arrive during its cast.
spec:RegisterStateExpr("prot_pal_self_heal", function()
    local heal = state.action[state.this_action]
    return heal ~= nil
        and state.offset == 0
        and state.OnToggleDisplay("defensives")
        and paladinContext() ~= nil
        and not state.paladin_incapacitated
        and buff.casting.down
        and plain(Facade.UnitIsDeadOrGhost("player")) == false
        and plain(Facade.IsMounted()) == false
        and plain(Facade.UnitOnTaxi("player")) == false
        and Hekili:CanSelfCastHelpfulSpell(heal.id)
        and plain(Facade.UnitAffectingCombat("player")) == (combat > 0)
end)

spec:RegisterStateExpr("prot_pal_emergency_heal", function()
    if not state.prot_pal_self_heal then
        return false
    end
    -- Do not spend all mana because a forecast eventually reaches the end of an immunity.
    -- The observed aura represents both Divine Shield and Divine Protection.
    local immunity = Facade.C_UnitAuras.GetPlayerAuraBySpellID(DIVINE_SHIELD[1])
    return not immunity or immunity.expirationTime > 0 and immunity.expirationTime - Facade.GetTime() <= state.gcd.max
end)

local function additionalAttacker()
    for unit in pairs(recovery.plates) do
        if
            plain(Facade.UnitIsUnit(unit, "target")) ~= true
            and plain(Facade.UnitExists(unit)) == true
            and plain(Facade.UnitCanAttack("player", unit)) == true
            and plain(Facade.UnitIsDead(unit)) ~= true
            and plain(Facade.UnitAffectingCombat(unit)) ~= false
        then
            return true
        end
    end
    return false
end

local function startableHeal()
    if not state.prot_pal_self_heal or state.moving then
        return nil
    end
    local heal = state.action[state.this_action]
    if heal.cost <= min(state.mana.lo, state.mana.actual_lo or state.mana.lo) then
        return heal
    end
end

-- Hardcasting interrupts melee and blocks. An active tank needs a full protected casting
-- window. While solo, a quick heal can still be worthwhile against a single ordinary enemy.
local function canCastHeal(large)
    local heal = startableHeal()
    if not heal then
        return false
    end
    if state.combat == 0 then
        return Facade.PlayerEatingOrDrinking() == false
    end
    local pressure = recovery.evidence()
    if pressure and (pressure.loose or pressure.other) then
        return false
    end
    local cast = heal.cast_time
    if state.buff.divine_shield.up and state.buff.divine_shield.remains >= cast then
        return true
    end
    if additionalAttacker() then
        return false
    end
    -- Healing does not break Repentance or Turn Undead. A controlled enemy can give us time
    -- to cast even though it is deliberately ineligible for every hostile recommendation.
    local controlled =
        max(state.debuff.hammer_of_justice.remains, state.debuff.repentance.remains, state.debuff.turn_undead.remains)
    if controlled > 0 and controlled >= cast and Facade.TargetInPlayerCombat() == true then
        return true
    end
    if not state.prot_pal_attack_target then
        return false
    end
    if not state.solo or plain(Facade.IsInRaid()) ~= false then
        return recovery.otherTank()
    end
    return not large and not state.boss and not state.target.is_boss
end

spec:RegisterStateExpr("prot_pal_cast_heal", function()
    return canCastHeal(false)
end)
spec:RegisterStateExpr("prot_pal_big_heal", function()
    return canCastHeal(true)
end)

-- If the pack is entirely ours, a cast at critical health may be the last available way
-- to live through it. The health-gated APL tries the trained instant defenses first.
spec:RegisterStateExpr("prot_pal_desperate_solo_heal", function()
    local heal = startableHeal()
    return heal ~= nil
        and state.prot_pal_solo_immunity
        and additionalAttacker()
        and state.buff.divine_shield.remains < heal.cast_time
end)

-- Against a single solo opponent a stun can buy a full cast. Reserve the mana for both actions.
local function canHealAfterStun(heal, manaLeft)
    return heal.known and not heal.disabled and heal.cost <= manaLeft and Hekili:CanSelfCastHelpfulSpell(heal.id)
end

spec:RegisterStateExpr("prot_pal_stun_to_heal", function()
    if
        not state.OnToggleDisplay("defensives")
        or not state.prot_pal_attack_target
        or not state.prot_pal_solo_immunity
        or state.moving
        or state.paladin_incapacitated
        or state.offset > 0
        or additionalAttacker()
        or Facade.TargetInPlayerCombat() ~= true
        or not target.within10
        or target.outside10
        or debuff.hammer_of_justice.up
        or buff.divine_shield.up
    then
        return false
    end
    local manaLeft = min(mana.lo, mana.actual_lo or mana.lo) - action.hammer_of_justice.cost
    return canHealAfterStun(action.flash_of_light, manaLeft) or canHealAfterStun(action.holy_light, manaLeft)
end)

local function hostileNPC(unit)
    return plain(Facade.UnitExists(unit)) == true
        and plain(Facade.UnitCanAttack("player", unit)) == true
        and plain(Facade.UnitIsDead(unit)) == false
        and plain(Facade.UnitIsPlayer(unit)) == false
end

spec:RegisterStateExpr("prot_pal_attack_target", function()
    local instance = paladinContext()
    if not instance or debuff.repentance.up or debuff.turn_undead.up or not hostileNPC("target") then
        return false
    end
    if target.is_dummy or Facade.TargetInPlayerCombat() == true then
        return true
    end
    -- A deliberately selected idle outdoor enemy can start a pull. Inside an instance,
    -- and once fighting outdoors, require evidence that the selected enemy belongs to our fight.
    return instance == "none"
        and plain(Facade.IsInRaid()) == false
        and (combat == 0 or state.false_start > 0)
        and plain(Facade.UnitAffectingCombat("target")) == false
end)

-- Verified raid trash uses the same mana and ground rules as dungeon trash. On a boss,
-- in an ongoing raid encounter, or with an unreadable raid classification, use the tanked raid priority.
local function raidPriority()
    if paladinContext() ~= "raid" and plain(Facade.IsInRaid()) ~= true then
        return false
    end
    if state.boss or state.target.is_boss or plain(Facade.C_InstanceEncounter.IsEncounterInProgress()) ~= false then
        return true
    end
    local kind, level = plain(Facade.UnitClassification("target")), plain(Facade.UnitLevel("target"))
    return type(level) ~= "number"
        or level <= 0
        or not (kind == "elite" or kind == "rareelite" or kind == "normal" or kind == "rare" or kind == "minus")
end

spec:RegisterStateExpr("prot_pal_raid_prep", function()
    return target.is_dummy or raidPriority()
end)

spec:RegisterStateExpr("prot_pal_sustained", function()
    return state.prot_pal_attack_target and state.prot_pal_raid_prep
end)

spec:RegisterStateExpr("prot_pal_field", function()
    return paladinContext() ~= nil and not target.is_dummy and not raidPriority()
end)

spec:RegisterStateExpr("prot_pal_durable", function()
    local kind = plain(Facade.UnitClassification("target"))
    return boss or target.is_boss or kind == "elite" or kind == "rareelite" or kind == "worldboss"
end)

spec:RegisterStateExpr("prot_pal_self_utility", function()
    return state.offset == 0 and Hekili:CanSelfCastHelpfulSpell(action[state.this_action].id)
end)

-- In group content dispels may be assigned or have encounter-specific consequences.
-- On an ordinary solo outdoor pull the shared aura reader identifies actual removable effects.
spec:RegisterStateExpr("prot_pal_solo_dispel", function()
    return state.solo
        and paladinContext() == "none"
        and plain(Facade.GetNumGroupMembers()) == 0
        and not state.boss
        and not state.target.is_boss
        and state.prot_pal_combat_defense
        and state.prot_pal_attack_target
        and not state.paladin_incapacitated
        and state.prot_pal_self_utility
end)

local function inGroundRange(unit, probe)
    if plain(Facade.C_Spell.IsSpellInRange(probe, unit)) == true then
        return true
    end
    local _, far = Facade.LibRangeCheck:GetRange(unit)
    far = plain(far)
    return type(far) == "number" and far <= 8
end

local function plateInOurFight(unit, victim)
    if plain(Facade.UnitAffectingCombat(unit)) ~= true then
        return false
    end
    local raid = plain(Facade.UnitInRaid(victim))
    return plain(Facade.UnitIsUnit(victim, "player")) == true
        or plain(Facade.UnitIsUnit(victim, "pet")) == true
        or plain(Facade.UnitInParty(victim)) == true
        or type(raid) == "number" and raid > 0
        or type(plain(Facade.UnitThreatSituation("player", unit))) == "number"
        or type(plain(Facade.UnitThreatSituation("pet", unit))) == "number"
end

-- Consecration is centered on the caster. Two readable plates establish two enemies in its radius
-- even if their relationship to the selected target is hidden. Stay with an existing nearby fight.
local packTime, packTarget, packNearby
local function groundPack()
    local t, key = Facade.GetTime(), Facade.TargetMemoryKey()
    if t == packTime and key == packTarget then
        return packNearby
    end
    packTime, packTarget = t, key
    packNearby = false
    if plain(Facade.UnitAffectingCombat("player")) ~= true then
        return false
    end
    local probe = HOLY_STRIKE[knownRank(HOLY_STRIKE)] or 6603
    local selectedNearby = hostileNPC("target") and inGroundRange("target", probe)
    local selectedEngaged = Facade.TargetInPlayerCombat() == true
    local foughtNearby = selectedNearby and selectedEngaged
    local count, distinct = 0, false
    for unit, victim in pairs(recovery.plates) do
        if hostileNPC(unit) and inGroundRange(unit, probe) then
            local same = plain(Facade.UnitIsUnit(unit, "target"))
            count, distinct = count + 1, distinct or same == false
            foughtNearby = foughtNearby or same == true and selectedEngaged or plateInOurFight(unit, victim)
            if foughtNearby and (count >= 2 or selectedNearby and distinct) then
                packNearby = true
                break
            end
        end
    end
    return packNearby
end

spec:RegisterStateExpr("prot_pal_pack", function()
    return state.max_targets ~= 1 and state.toggle.mode ~= "single" and groundPack()
end)

spec:RegisterStateExpr("prot_pal_tanking", function()
    if target.is_dummy then
        return true
    end
    local role = Facade.GroupRole("player")
    if recovery.otherTank() then
        return false
    end
    if solo and not (state.prot_pal_raid_prep and role == "TANK") then
        return equipped.shield and (state.prot_pal_durable or state.prot_pal_pack)
    end
    if role ~= "TANK" and role ~= "NONE" then
        return false
    end
    return role == "TANK" or recovery.holdingTarget()
end)

-- Righteous Fury is self upkeep for Protection, including an assigned off-tank.
-- An unassigned group can use the selected spec unless someone else has the tank assignment.
spec:RegisterStateExpr("prot_pal_maintain_fury", function()
    if
        not paladinContext()
        or buff.righteous_fury.up
        or buff.casting.up
        or state.paladin_incapacitated
        or plain(Facade.UnitIsDeadOrGhost("player")) ~= false
        or plain(Facade.IsMounted()) ~= false
        or plain(Facade.UnitOnTaxi("player")) ~= false
        or plain(Facade.UnitHasVehicleUI("player")) ~= false
        or action.righteous_fury.cost > min(mana.lo, mana.actual_lo or mana.lo)
        or Facade.C_UnitAuras.GetPlayerAuraBySpellID(RIGHTEOUS_FURY[1])
    then
        return false
    end
    local inCombat = plain(Facade.UnitAffectingCombat("player"))
    if inCombat == nil or not inCombat and Facade.PlayerEatingOrDrinking() ~= false then
        return false
    end
    local grouped = plain(Facade.IsInGroup())
    if grouped == false then
        return true
    end
    local ownRole = Facade.GroupRole("player")
    if grouped ~= true or ownRole ~= "TANK" and ownRole ~= "NONE" then
        return false
    end
    if ownRole == "TANK" then
        return true
    end
    local raid, count = plain(Facade.IsInRaid()), plain(Facade.GetNumGroupMembers())
    if raid == nil or type(count) ~= "number" or count < 1 or recovery.otherTank() then
        return false
    end
    local prefix = raid and "raid" or "party"
    for i = 1, raid and count or count - 1 do
        if Facade.GroupRole(prefix .. i) == "TANK" then
            return false
        end
    end
    return true
end)

spec:RegisterStateExpr("prot_pal_aura_missing", function()
    return buff.retribution_aura.down
        and buff.devotion_aura.down
        and buff.concentration_aura.down
        and buff.sanctity_aura.down
        and buff.fire_resistance_aura.down
        and buff.frost_resistance_aura.down
        and buff.shadow_resistance_aura.down
end)

spec:RegisterStateExpr("prot_pal_start_attack", function()
    return state.prot_pal_field
        and state.prot_pal_attack_target
        and state.weapon.size > 0
        and target.within5
        and not target.outside5
        and plain(Facade.C_Spell.IsCurrentSpell(6603)) == false
        and buff.paladin_autoattacking.down
end)

spec:RegisterHook("reset_precast", function()
    if state.spec.protection then
        if plain(Facade.C_Spell.IsCurrentSpell(6603)) == true then
            applyBuff("paladin_autoattacking")
        elseif buff.paladin_autoattacking.up then
            removeBuff("paladin_autoattacking")
        end
    end
end)

spec:RegisterStateExpr("prot_pal_shield_pressure", function()
    if not equipped.shield then
        return false
    end
    local inMelee = target.within5 and not target.outside5
    if solo then
        -- Threat numbers need not exist for a solo player. A confirmed engaged melee enemy
        -- targeting us is the evidence that a block can help on a durable pull or pack.
        return (state.prot_pal_durable or state.prot_pal_pack)
            and (
                inMelee
                    and Facade.TargetInPlayerCombat() == true
                    and plain(Facade.UnitIsUnit("targettarget", "player")) == true
                or state.prot_pal_other_melee > 0
            )
    end
    return inMelee and recovery.holdingTarget() or state.prot_pal_other_melee > 0
end)

-- Expensive discretionary spells leave room for the next Holy Strike and, under melee pressure,
-- the next Holy Shield. The live lower bound prevents a forecasted mana return funding a cast early.
spec:RegisterStateExpr("prot_pal_spare_mana", function()
    local available = min(mana.lo, mana.actual_lo or mana.lo)
    if action.holy_strike.known and not action.holy_strike.disabled then
        available = available - action.holy_strike.cost
    end
    if
        state.toggle.defensives
        and state.prot_pal_shield_pressure
        and action.holy_shield.known
        and not action.holy_shield.disabled
    then
        available = available - action.holy_shield.cost
    end
    return available
end)

spec:RegisterStateExpr("prot_pal_ground_safe", function()
    return paladinContext() ~= nil
        and hostileNPC("target")
        and (target.is_dummy or Facade.TargetInPlayerCombat() == true)
end)

local function canConsecrate()
    local consecration = state.action.consecration
    return consecration.known
        and not consecration.disabled
        and state.prot_pal_spare_mana >= consecration.cost
        and state.debuff.consecrated_ground.remains <= state.gcd.max
end

spec:RegisterStateExpr("prot_pal_can_consecrate", function()
    return state.prot_pal_ground_safe and canConsecrate()
end)

spec:RegisterStateExpr("prot_pal_consecrate_pack", function()
    return state.prot_pal_pack and canConsecrate()
end)

-- A self absorb can help through a target switch or with no enemy selected. Read player combat
-- directly so a simulated pull in a later recommendation slot never spends a defensive.
spec:RegisterStateExpr("prot_pal_combat_defense", function()
    return paladinContext() ~= nil
        and plain(Facade.UnitAffectingCombat("player")) == true
        and plain(Facade.UnitIsDeadOrGhost("player")) == false
        and not target.is_dummy
end)

do
    local function attackingMe(unit, victim)
        return plain(Facade.UnitExists(unit)) == true
            and plain(Facade.UnitIsDead(unit)) == false
            and plain(Facade.UnitCanAttack("player", unit)) == true
            and plain(Facade.UnitIsPlayer(unit)) == false
            and plain(Facade.UnitAffectingCombat(unit)) == true
            and plain(Facade.UnitIsUnit(victim, "player")) == true
    end

    -- Changing to a loose caster does not stop the other mobs' melee swings. Count only
    -- distinct engaged nameplates with a positive melee range reading and the Paladin as victim.
    local scanTime, scanTarget, otherMelee
    spec:RegisterStateExpr("prot_pal_other_melee", function()
        local t, key = Facade.GetTime(), Facade.TargetMemoryKey()
        if t ~= scanTime or key ~= scanTarget then
            scanTime, scanTarget, otherMelee = t, key, 0
            local probe = HOLY_STRIKE[knownRank(HOLY_STRIKE)] or 6603
            for unit, victim in pairs(recovery.plates) do
                if
                    plain(Facade.UnitIsUnit(unit, "target")) == false
                    and attackingMe(unit, victim)
                    and plain(Facade.C_Spell.IsSpellInRange(probe, unit)) == true
                then
                    otherMelee = otherMelee + 1
                end
            end
        end
        return otherMelee
    end)

    -- UNIT_COMBAT can identify a real hit on us even without a selected enemy or attacker GUID.
    -- Hidden amounts cannot establish its size. Three actual melee attackers are separate evidence.
    local hardHitUntil = 0
    spec:RegisterUnitEvent("UNIT_COMBAT", "player", nil, function(_, _, kind, _, amount)
        amount = plain(amount)
        if state.spec.protection and plain(kind) == "WOUND" and type(amount) == "number" and amount > 0 then
            local maximum = Facade.PlayerHealthMaximum()
            if maximum and amount >= maximum * 0.25 then
                hardHitUntil = Facade.GetTime() + 5
            end
        end
    end)
    local function clearHit()
        hardHitUntil = 0
    end
    spec:RegisterEvent("PLAYER_REGEN_ENABLED", clearHit)
    spec:RegisterEvent("PLAYER_ENTERING_WORLD", clearHit)

    spec:RegisterStateExpr("prot_pal_heavy_pressure", function()
        if not state.prot_pal_combat_defense then
            return false
        end
        if Facade.GetTime() < hardHitUntil then
            return true
        end
        local others = state.prot_pal_other_melee
        return others >= 3
            or others >= 2 and target.within5 and not target.outside5 and attackingMe("target", "targettarget")
    end)

    spec:RegisterStateExpr("prot_pal_iron_creed_due", function()
        return talent.iron_creed.enabled
            and action.righteous_fury.known
            and buff.righteous_fury.up
            and buff.iron_creed.remains <= gcd.max
    end)

    -- Temporary immunity makes mobs ignore the Paladin. Only offer it on an ordinary outdoor
    -- solo fight where the visible combatants are enemies attacking us and nobody else can be seen
    -- sharing the pull. Unknown roles, victims or encounter state do not establish that.
    local function soloOpponent(unit, victim)
        if
            plain(Facade.UnitExists(unit)) == false
            or plain(Facade.UnitIsDead(unit)) == true
            or plain(Facade.UnitAffectingCombat(unit)) == false
            or plain(Facade.UnitIsUnit(unit, "player")) == true
        then
            return true, false
        end
        local level = plain(Facade.UnitLevel(unit))
        local kind = plain(Facade.UnitClassification(unit))
        -- Insecure tank threat can expose an ungrouped ally even when their plate is hidden.
        -- A truly solo enemy may have no threat number at all.
        local threat = plain(Facade.UnitThreatSituation("player", unit))
        local mine = attackingMe(unit, victim)
            and (threat == nil or threat == 3)
            and type(level) == "number"
            and level > 0
            and (kind == "normal" or kind == "elite" or kind == "rare" or kind == "rareelite" or kind == "minus")
        return mine, mine
    end

    spec:RegisterStateExpr("prot_pal_solo_immunity", function()
        if
            not state.prot_pal_combat_defense
            or paladinContext() ~= "none"
            or not solo
            or boss
            or target.is_boss
            or state.encounterID > 0
            or plain(Facade.C_InstanceEncounter.IsEncounterInProgress()) ~= false
            or plain(Facade.IsInGroup()) ~= false
            or plain(Facade.IsInRaid()) ~= false
            or plain(Facade.GetNumGroupMembers()) ~= 0
            or plain(Facade.UnitExists("pet")) ~= false
            or plain(Facade.UnitExists("boss1")) ~= false
        then
            return false
        end
        local safe, opponent = soloOpponent("target", "targettarget")
        if not safe or not soloOpponent("focus", "focustarget") or not soloOpponent("mouseover", "mouseovertarget") then
            return false
        end
        for unit, victim in pairs(recovery.plates) do
            local alone, mine = soloOpponent(unit, victim)
            if not alone then
                return false
            end
            opponent = opponent or mine
        end
        return opponent
    end)
end

-- The time to the next main-hand swing (Hekili_Warrior/Warrior.lua's, after Hekili's Classic profile): the swing gap
-- Consecration and Exorcism wait for.
spec:RegisterStateExpr("mainhand_remains", function()
    local mh = nextMH
    if mh == 0 then
        -- Before the first swing row, the engine anchors the hand at combat start. Outside combat there is no swing.
        local anchor = state.swings.mainhand
        mh = combat > 0 and anchor > 0 and anchor or now
    end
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

-- Unsealed Wrath's Echoes (wowsims talents_retribution.go applyUnsealedWrath): a landed melee hit stores a stack of the
-- active seal's Echo and spends the other Echoes (Seal of the Crusader has none: a hit under it changes nothing). The
-- reaction below runs it at our landed main-hand swing.
local ECHO_OF = {
    seal_of_command = "echo_of_command",
    seal_of_righteousness = "echo_of_righteousness",
    seal_of_fury = "echo_of_fury",
    seal_of_justice = "echo_of_justice",
    seal_of_light = "echo_of_light",
    seal_of_wisdom = "echo_of_wisdom",
}
local ECHOES = {
    "echo_of_command",
    "echo_of_righteousness",
    "echo_of_fury",
    "echo_of_justice",
    "echo_of_light",
    "echo_of_wisdom",
}
-- The Echoes at a landed main-hand swing, and only there (the Retribution log stores no Echo at a Holy Strike's hit,
-- 3.50 and 13.50). The core runs it as of the swing's time (a seal swapped before its row is not yet up).
-- Unsealed Wrath's proc cooldown, 0.1 s (1310735's ICDMs on 70938, hotfix push 114060; wowsims 8f7ad04996): every
-- proc refreshes the own Echo to its full 15 s, so one with more than 14.9 s left was stored under 0.1 s ago, and an
-- extra attack in that swing's instant (Windfury Totem's, an item's) neither stores nor spends.
-- shortcut: a proc under another seal inside those 0.1 s is not seen; upgrade if reactions get their own cooldown.
local ECHO_TIME, UNSEALED_WRATH_ICD = 15, 0.1
local function landing()
    if not talent.twist_of_light.enabled then
        return
    end
    local own
    for i = 1, #SEALS do
        if ECHO_OF[SEALS[i]] and buff[SEALS[i]].up then
            own = ECHO_OF[SEALS[i]]
        end
    end
    if not own or buff[own].remains > ECHO_TIME - UNSEALED_WRATH_ICD then
        return
    end
    for i = 1, #ECHOES do
        if ECHOES[i] == own then
            addStack(own)
        elseif buff[ECHOES[i]].up then
            removeBuff(ECHOES[i])
        end
    end
end
spec:RegisterReaction("unsealed_wrath", { who = "target", outcome = "land", hand = "main", now = landing })

-- A Holy Strike's effects, the `now` and the `handler` (two closures). A Shieldsworn Holy Strike with a shield restores
-- 4% of the maximum mana only when it lands (the Shield Specialization trigger, wowsims talents_protection.go:137-174: its
-- chance is 100% at rank 2 only; 105 at 2627 in the Protection log, none on the log's misses and dodges) and grants the
-- spell block for 6 s on every strike, avoided too (wowsims 61607b27d7); under Righteous Fury it grants Iron Creed's 6 s. `landed` (the `handler`'s: the simulation's
-- forecast) adds the mana. The belief's `now` does not: an avoid undoes only a target aura (Families/Now.lua), so a
-- gain at the cast would stay on a miss and promote a cast we cannot afford; its `onLand` (audit C10, run at a paid
-- wound or crit) adds the mana. Live that is idle until target rows are plain again (gaps.md).
local function holyStruck(landed)
    return function()
        if talent.shieldsworn.enabled and equipped.shield then
            if landed and talent.shield_specialization.rank >= 2 then
                gain(0.04 * mana.max, "mana")
            end
            applyBuff("shieldsworn_block")
        end
        if talent.iron_creed.enabled and buff.righteous_fury.up then
            applyBuff("iron_creed")
        end
    end
end

-- Holy Strike's landed hit (`onLand`): Shieldsworn's mana only (the cast's `now` has the auras).
local function holyLanded()
    return function()
        if talent.shieldsworn.enabled and equipped.shield and talent.shield_specialization.rank >= 2 then
            gain(0.04 * mana.max, "mana")
        end
    end
end

-- Forbearance's length: 60 s, 5 s shorter a rank of Sacred Duty (wowsims forbearance.go) and 10 s shorter under the
-- Justice Battleplate 5-piece (1301697); given the caller's `talent` and `set_bonus` (a cost or effect function runs in
-- the state's environment, this helper in the file's).
local function forbearanceTime(t, sb)
    return 60 - 5 * t.sacred_duty.rank - (sb.justice_battleplate_5pc > 0 and 10 or 0)
end

-- Templar's Bulwark's effects (the `now` and the `handler`): the absorb, and Forbearance.
local function templarsBulwark()
    return function()
        applyBuff("templars_bulwark")
        applyBuff("forbearance", forbearanceTime(talent, set_bonus))
    end
end

-- The coverage abilities' shared pieces (each returns a function that runs in the state's environment).
local function plainCost(costs, ids)
    return function()
        return byRank(costs, ids)
    end
end
local function benedictionCost(costs, ids)
    return function()
        return byRank(costs, ids) * (1 - 0.02 * talent.benediction.rank)
    end
end
-- Purifying Power (429144): -10% a rank on Cleanse and Purify, 8% of base mana.
local function cleanseCost()
    return function()
        return 0.08
    end
end
local function spendsFavor()
    return function()
        removeBuff("divine_favor")
    end
end
local function stuns(key)
    return function()
        applyDebuff("target", key)
    end
end
-- A shield: the invulnerability (one aura for both shields: the Cooldown Manager's item links both) and Forbearance.
-- Both shields share Category 37 (pin: 300 s, Sacred Duty -30 s a rank), so a press starts the other's cooldown.
local function shielded(ids, short, long, other)
    return function()
        applyBuff("divine_shield", knownRank(ids) >= 2 and long or short)
        applyBuff("forbearance", forbearanceTime(talent, set_bonus))
        setCooldown(other, 300 - 30 * talent.sacred_duty.rank)
    end
end

spec:RegisterAbilities({
    recover_threat = {
        name = L["Recover Threat"],
        texture = Hekili.TargetSwapTexture,
        unlisted = true,
        targetSwap = true,
        targetSwapSafe = recovery.safeLanding,
        gcd = "off",
        startsCombat = false,
        usable = function()
            return state.prot_paladin_recover_threat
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
        nobuff = "paladin_autoattacking",
        usable = function()
            return state.prot_pal_start_attack
        end,
        handler = function()
            applyBuff("paladin_autoattacking")
        end,
    },
    seal_of_command = seal("seal_of_command", SEAL_OF_COMMAND, SEAL_OF_COMMAND_COST),
    seal_of_righteousness = seal("seal_of_righteousness", SEAL_OF_RIGHTEOUSNESS, SEAL_OF_RIGHTEOUSNESS_COST),
    seal_of_the_crusader = seal("seal_of_the_crusader", SEAL_OF_THE_CRUSADER, SEAL_OF_THE_CRUSADER_COST),
    seal_of_fury = seal("seal_of_fury", SEAL_OF_FURY, SEAL_OF_FURY_COST),
    seal_of_justice = seal("seal_of_justice", SEAL_OF_JUSTICE, SEAL_OF_JUSTICE_COST),
    seal_of_light = seal("seal_of_light", SEAL_OF_LIGHT, SEAL_OF_LIGHT_COST),
    seal_of_wisdom = seal("seal_of_wisdom", SEAL_OF_WISDOM, SEAL_OF_WISDOM_COST),

    -- Unleashes the seal up (it stays up: wowsims judgement.go, the DB2 tooltip).
    judgement = {
        id = 20271,
        cast = 0,
        -- Improved Judgement (25956, Forever DB2: aura 107 misc 11, -1000 ms a rank): 1 s shorter a rank; the Justice
        -- Battlegear 5-piece (1301702): 0.5 s shorter
        cooldown = function()
            return 10 - talent.improved_judgement.rank - (set_bonus.justice_battlegear_5pc > 0 and 0.5 or 0)
        end,
        gcd = "off",

        spend = function()
            return 0.06
        end,
        spendType = "mana",

        startsCombat = true,
        known = knows({ 20271 }),
        ladder = false, -- also needs a seal: a short answer may be the seal (C9)

        usable = function()
            return seal_up, "requires a seal"
        end,

        now = judgementCast(true),
        handler = judgementCast(),
    },

    -- Forever-only (talent; hotfix 113554, wowsims swift_judgement.go): a second Judgement on its own 60 s cooldown,
    -- free, off the GCD, no reset of Judgement's.
    swift_judgement = {
        id = 1310994,
        cast = 0,
        cooldown = 60,
        gcd = "off",

        startsCombat = true,
        known = knows({ 1310994 }),

        usable = function()
            return seal_up, "requires a seal"
        end,

        now = judgementCast(true),
        handler = judgementCast(),
    },

    -- Only at or below 20% of the target's health: the belief's target health reads the usability answer. Champion of
    -- the Light (1311084, 5 ranks; hotfix 113554, wowsims applyChampionOfTheLight): its cast 0.2 s shorter a rank.
    hammer_of_wrath = {
        id = 24275,
        expects = "travel",
        velocity = 35,
        school = "holy",
        copy = rest(HAMMER_OF_WRATH),
        cast = function()
            return max(0, 1 - 0.2 * talent.champion_of_the_light.rank)
        end,
        cooldown = 6,
        gcd = "totem",

        spend = function() -- Holy Conduit only (Benediction's mask leaves it out)
            return byRank(HAMMER_OF_WRATH_COST, HAMMER_OF_WRATH) * (1 - 0.2 * talent.holy_conduit.rank)
        end,
        spendType = "mana",

        startsCombat = true,
        known = knows(HAMMER_OF_WRATH),
        healthGate = 0.2,

        usable = function()
            return reactive(HAMMER_OF_WRATH), "requires target health under 20 percent"
        end,
    },

    holy_strike = {
        id = 679,
        copy = rest(HOLY_STRIKE),
        cast = 0,
        cooldown = function() -- Shieldsworn (1328544; hotfix 113554, wowsims holy_strike.go): 4 s off
            return talent.shieldsworn.enabled and 6 or 10
        end,
        gcd = "spell",

        spend = function()
            return byRank(HOLY_STRIKE_COST, HOLY_STRIKE) * (1 - 0.02 * talent.benediction.rank)
        end,
        spendType = "mana",

        startsCombat = true,
        known = knows(HOLY_STRIKE),

        now = holyStruck(),
        handler = holyStruck(true),
        onLand = holyLanded(),
    },

    consecration = {
        id = 26573,
        copy = rest(CONSECRATION),
        cast = 0,
        cooldown = 8,
        gcd = "spell",

        spend = conduitCost(CONSECRATION_COST, CONSECRATION),
        spendType = "mana",

        startsCombat = true,
        known = knows(CONSECRATION),

        now = function()
            applyDebuff("target", "consecrated_ground")
        end,

        handler = function()
            applyDebuff("target", "consecrated_ground")
        end,
    },

    exorcism = {
        id = 879,
        copy = rest(EXORCISM),
        cast = 0,
        cooldown = function() -- Purifying Power (429144): -17/-33% (the pin's curve; mask 1:2097152, 2:1073750016)
            return 15 * (1 - PURIFYING_POWER_CD[talent.purifying_power.rank])
        end,
        gcd = "spell",

        spend = conduitCost(EXORCISM_COST, EXORCISM),
        spendType = "mana",

        startsCombat = true,
        known = knows(EXORCISM),

        -- The 879 ranks (Holy) hit only an Undead or Demon target (the DB2 tooltip; wowsims casts none at its
        -- Mechanical target); the 415068 ranks any target, still a living attackable one (L1160).
        usable_on = function()
            if knownRank(EXORCISM) < EXORCISM_ANY then
                return UNDEAD_DEMON
            end
            return ANY_TYPE
        end,
    },

    holy_shock = {
        id = 1311606,
        copy = rest(HOLY_SHOCK),
        cast = 0,
        cooldown = function() -- the Justice Armor 5-piece (1301694): 1 s shorter
            return set_bonus.justice_armor_5pc > 0 and 9 or 10
        end,
        gcd = "spell",

        spend = function()
            return byRank(HOLY_SHOCK_COST, HOLY_SHOCK) * (1 - 0.02 * talent.benediction.rank)
        end,
        spendType = "mana",

        startsCombat = true,
        known = knows(HOLY_SHOCK),

        now = function()
            removeBuff("divine_favor")
        end,

        handler = function()
            removeBuff("divine_favor")
        end,
    },

    divine_favor = selfBuff("divine_favor", { 20216 }, {
        cooldown = 120,
        cooldownAfter = "divine_favor", -- cooldown on event (attribute 0x02000000): it starts when the aura ends
        gcd = "off",
        spend = 0.04,
        spendType = "mana",
        toggle = "cooldowns",
    }),

    holy_shield = {
        id = 20925,
        copy = rest(HOLY_SHIELD),
        cast = 0,
        cooldown = 10,
        gcd = "spell",

        spend = function()
            return byRank(HOLY_SHIELD_COST, HOLY_SHIELD) * (1 - 0.02 * talent.benediction.rank)
        end,
        spendType = "mana",

        startsCombat = false,
        known = knows(HOLY_SHIELD),
        equipped = "shield",

        now = function()
            applyBuff("holy_shield", nil, 4)
        end,

        handler = function()
            applyBuff("holy_shield", nil, 4)
        end,
    },

    -- Templar's Bulwark (talent 1311015; wowsims templars_bulwark.go, a major cooldown the default casts at the pull): an
    -- absorb of the maximum health for 8 s and Forbearance, 110 mana, 300 s less 30 s a rank of Sacred Duty; refused
    -- under Forbearance.
    templars_bulwark = {
        id = 1311015,
        cast = 0,
        cooldown = function()
            return 300 - 30 * talent.sacred_duty.rank
        end,
        gcd = "off",

        spend = function() -- Benediction's mask names Bulwark (2:2097152)
            return 110 * (1 - 0.02 * talent.benediction.rank)
        end,
        spendType = "mana",

        startsCombat = false,
        toggle = "defensives",
        known = knows({ 1311015 }),

        usable = function()
            return not buff.forbearance.up, "forbearance"
        end,

        now = templarsBulwark(),
        handler = templarsBulwark(),
    },

    -- Lane A (coverage): the heals, the blessings and shields, and the utility spells a Paladin presses (a manual press
    -- costs what it costs and starts its cooldown). Values: the pin's rows; Benediction's mask (20101) takes the stuns,
    -- cleanses, blessings, shields, Repentance and Templar's Bulwark, not the heals, Holy Wrath, Turn Undead or Light's Vigil.
    -- A heal or Holy Shock spends Divine Favor (its mask 0:2149605376: Holy Light, Flash of Light, Holy Shock).
    holy_light = {
        id = 635,
        copy = rest(HOLY_LIGHT),
        defensives = true,
        cast = 2.5,
        cooldown = 0,
        gcd = "spell",

        spend = plainCost(HOLY_LIGHT_COST, HOLY_LIGHT),
        spendType = "mana",

        startsCombat = false,
        known = knows(HOLY_LIGHT),

        now = spendsFavor(),
        handler = spendsFavor(),
    },

    flash_of_light = {
        id = 19750,
        copy = rest(FLASH_OF_LIGHT),
        defensives = true,
        cast = 1.5,
        cooldown = 0,
        gcd = "spell",

        spend = plainCost(FLASH_OF_LIGHT_COST, FLASH_OF_LIGHT),
        spendType = "mana",

        startsCombat = false,
        known = knows(FLASH_OF_LIGHT),

        now = spendsFavor(),
        handler = spendsFavor(),
    },

    -- Lay on Hands empties our pool without interrupting spirit regeneration. Only its recipient
    -- receives the rank's mana. The observed cast tracks the selected unit, which a macro can override.
    lay_on_hands = {
        id = 633,
        copy = rest(LAY_ON_HANDS),
        defensives = true,
        cast = 0,
        cooldown = 1200,
        gcd = "spell",

        startsCombat = false,
        known = knows(LAY_ON_HANDS),
        toggle = "defensives",

        now = function()
            capResource("mana", 0)
            -- Until a readable mana sample arrives, the recipient of a manual cast is unknown.
            -- luacheck: push read globals resetResource cast_id
            resetResource("mana", 0, LAY_ON_HANDS_MANA[cast_id])
            -- luacheck: pop
        end,
        handler = function()
            capResource("mana", 0)
            if
                state.this_action ~= "lay_on_hands"
                or not state.spec.protection
                or state.hardcast
                or state.player.queued_ability == "lay_on_hands"
            then
                return
            end
            local selfCast, boundID = Hekili:CanSelfCastHelpfulSpell(LAY_ON_HANDS[1])
            local amount = selfCast and LAY_ON_HANDS_MANA[boundID or LAY_ON_HANDS[knownRank(LAY_ON_HANDS)]]
            if amount and amount > 0 then
                gain(amount, "mana")
            end
        end,
    },

    -- Holy Conduit's cost cut and Purifying Power's cooldown cut (neither Benediction: not in its mask); Undead and Demons.
    holy_wrath = {
        id = 2812,
        copy = rest(HOLY_WRATH),
        cast = 2,
        cooldown = function()
            return 60 * (1 - PURIFYING_POWER_CD[talent.purifying_power.rank])
        end,
        gcd = "spell",

        spend = function()
            return byRank(HOLY_WRATH_COST, HOLY_WRATH) * (1 - 0.2 * talent.holy_conduit.rank)
        end,
        spendType = "mana",

        startsCombat = true,
        known = knows(HOLY_WRATH),

        usable_on = function()
            return UNDEAD_DEMON
        end,
        range = 20, -- the radius around the caster (the pin: RadiusMax 20); checked by the range filter
        -- Self-centred: its own range answer is nil on every target (L187). A known 879 Exorcism rank (the same two
        -- types) confirms the target's type while it reads secret; a 415068 rank hits any target, so it confirms none.
        rangeSpell = function()
            local r = knownRank(EXORCISM)
            if r > 0 and r < EXORCISM_ANY then
                return EXORCISM[r]
            end
        end,
    },

    -- Improved Hammer of Justice (20487): -5 s a rank.
    hammer_of_justice = {
        id = 853,
        copy = rest(HAMMER_OF_JUSTICE),
        cast = 0,
        cooldown = function()
            return 60 - 5 * talent.improved_hammer_of_justice.rank
        end,
        gcd = "spell",

        spend = benedictionCost(HAMMER_OF_JUSTICE_COST, HAMMER_OF_JUSTICE),
        spendType = "mana",

        startsCombat = true,
        known = knows(HAMMER_OF_JUSTICE),
        debuffApplication = "hammer_of_justice",
        priorityInterruptRange = { 0, 10 },
        priorityInterruptStun = true,

        now = stuns("hammer_of_justice"),
        handler = stuns("hammer_of_justice"),
    },

    -- Purifying Power (429144): -10/-20% cost.
    cleanse = {
        id = 4987,
        cast = 0,
        cooldown = 0,
        gcd = "spell",

        spend = cleanseCost(),
        spendType = "mana",

        startsCombat = false,
        toggle = "defensives",
        known = knows({ 4987 }),
    },

    purify = {
        id = 1152,
        cast = 0,
        cooldown = 0,
        gcd = "spell",

        spend = cleanseCost(),
        spendType = "mana",

        startsCombat = false,
        toggle = "defensives",
        known = knows({ 1152 }),
    },

    -- Guardian's Favor (20174): Freedom lasts 3 s longer a rank, Protection's cooldown is 60 s shorter a rank.
    blessing_of_freedom = {
        id = 1044,
        cast = 0,
        cooldown = 20,
        gcd = "spell",

        spend = function()
            return 0.1
        end,
        spendType = "mana",

        startsCombat = false,
        toggle = "defensives",
        known = knows({ 1044 }),

        now = function()
            applyBuff("blessing_of_freedom", 10 + 3 * talent.guardians_favor.rank)
        end,
        handler = function()
            applyBuff("blessing_of_freedom", 10 + 3 * talent.guardians_favor.rank)
        end,
    },

    blessing_of_protection = {
        id = 1022,
        copy = rest(BLESSING_OF_PROTECTION),
        cast = 0,
        cooldown = function()
            return 300 - 60 * talent.guardians_favor.rank
        end,
        gcd = "spell",

        spend = benedictionCost(BLESSING_OF_PROTECTION_COST, BLESSING_OF_PROTECTION),
        spendType = "mana",

        startsCombat = false,
        known = knows(BLESSING_OF_PROTECTION),

        usable = function()
            return not buff.forbearance.up, "forbearance"
        end,

        now = function()
            applyBuff("blessing_of_protection")
            applyBuff("forbearance", forbearanceTime(talent, set_bonus))
        end,
        handler = function()
            applyBuff("blessing_of_protection")
            applyBuff("forbearance", forbearanceTime(talent, set_bonus))
        end,
    },

    blessing_of_sacrifice = {
        id = 6940,
        copy = rest(BLESSING_OF_SACRIFICE),
        cast = 0,
        cooldown = 0,
        gcd = "spell",

        spend = benedictionCost(BLESSING_OF_SACRIFICE_COST, BLESSING_OF_SACRIFICE),
        spendType = "mana",

        startsCombat = false,
        known = knows(BLESSING_OF_SACRIFICE),

        now = function()
            applyBuff("blessing_of_sacrifice")
        end,
        handler = function()
            applyBuff("blessing_of_sacrifice")
        end,
    },

    -- Sacred Duty (1224697): -30/-60 s on both shields' cooldown; both bring Forbearance and refuse under it.
    divine_shield = {
        id = 642,
        copy = rest(DIVINE_SHIELD),
        cast = 0,
        cooldown = function()
            return 300 - 30 * talent.sacred_duty.rank
        end,
        gcd = "spell",

        spend = benedictionCost(DIVINE_SHIELD_COST, DIVINE_SHIELD),
        spendType = "mana",

        startsCombat = false,
        known = knows(DIVINE_SHIELD),
        toggle = "defensives",

        usable = function()
            return not buff.forbearance.up, "forbearance"
        end,

        now = shielded(DIVINE_SHIELD, 10, 12, "divine_protection"),
        handler = shielded(DIVINE_SHIELD, 10, 12, "divine_protection"),
    },

    divine_protection = {
        id = 498,
        copy = rest(DIVINE_PROTECTION),
        cast = 0,
        cooldown = function()
            return 300 - 30 * talent.sacred_duty.rank
        end,
        gcd = "spell",

        spend = benedictionCost(DIVINE_PROTECTION_COST, DIVINE_PROTECTION),
        spendType = "mana",

        startsCombat = false,
        known = knows(DIVINE_PROTECTION),
        toggle = "defensives",

        usable = function()
            return not buff.forbearance.up, "forbearance"
        end,

        now = shielded(DIVINE_PROTECTION, 6, 8, "divine_shield"),
        handler = shielded(DIVINE_PROTECTION, 6, 8, "divine_shield"),
    },

    repentance = {
        id = 20066,
        cast = 0,
        cooldown = 60,
        gcd = "spell",

        spend = function()
            return 60 * (1 - 0.02 * talent.benediction.rank)
        end,
        spendType = "mana",

        startsCombat = true,
        known = knows({ 20066 }),

        now = stuns("repentance"),
        handler = stuns("repentance"),
    },

    -- Turn Evil (1328370): -0.5/-1 s cast, -5/-10 s cooldown (its three ranks override these; same costs).
    turn_undead = {
        id = 2878,
        copy = rest(TURN_UNDEAD),
        cast = function()
            return 1.5 - 0.5 * talent.turn_evil.rank
        end,
        cooldown = function()
            return 30 - 5 * talent.turn_evil.rank
        end,
        gcd = "spell",

        spend = plainCost(TURN_UNDEAD_COST, TURN_UNDEAD),
        spendType = "mana",

        startsCombat = true,
        known = knows(TURN_UNDEAD),

        now = stuns("turn_undead"),
        handler = stuns("turn_undead"),
    },

    divine_intervention = {
        id = 19752,
        cast = 0,
        cooldown = 3600,
        gcd = "spell",

        startsCombat = false,
        known = knows({ 19752 }),
    },

    -- The Holy talent (1310911): a 30 s buff on the target and the caster; its Holy Shock cooldown skip is unmodelled.
    lights_vigil = {
        id = 1310911,
        copy = rest(LIGHTS_VIGIL),
        cast = 1.5,
        cooldown = 6,
        gcd = "spell",

        spend = plainCost(LIGHTS_VIGIL_COST, LIGHTS_VIGIL),
        spendType = "mana",

        startsCombat = false,
        known = knows(LIGHTS_VIGIL),

        now = function()
            applyBuff("lights_vigil")
        end,
        handler = function()
            applyBuff("lights_vigil")
        end,
    },

    oath_of_light = {
        id = 1328548,
        cast = 0,
        cooldown = 0,
        gcd = "spell",

        spend = 0.08,
        spendType = "mana",

        startsCombat = false,
        known = knows({ 1328548 }),

        now = function()
            applyBuff("oath_of_light")
        end,
        handler = function()
            applyBuff("oath_of_light")
        end,
    },

    -- Forever-only (level 20, 180 s): pushback and mechanic immunity for 6 s; no cost row.
    voice_of_truth = {
        id = 1310897,
        cast = 0,
        cooldown = 180,
        gcd = "off",

        startsCombat = false,
        known = knows({ 1310897 }),

        now = function()
            applyBuff("voice_of_truth")
        end,
        handler = function()
            applyBuff("voice_of_truth")
        end,
    },

    righteous_fury = selfBuff("righteous_fury", RIGHTEOUS_FURY, {
        spend = function()
            if
                buff.the_quick_and_the_dead.up
                and combat == 0
                and plain(Facade.UnitAffectingCombat("player")) == false
            then
                return 0
            end
            return 0.3 -- Benediction discounts the rounded cost through RegisterCostMod.
        end,
        spendType = "mana",
    }),
    retribution_aura = selfBuff("retribution_aura", RETRIBUTION_AURA),
    devotion_aura = selfBuff("devotion_aura", DEVOTION_AURA),
    concentration_aura = selfBuff("concentration_aura", CONCENTRATION_AURA),
    fire_resistance_aura = selfBuff("fire_resistance_aura", FIRE_RESISTANCE_AURA),
    frost_resistance_aura = selfBuff("frost_resistance_aura", FROST_RESISTANCE_AURA),
    shadow_resistance_aura = selfBuff("shadow_resistance_aura", SHADOW_RESISTANCE_AURA),
})

-- Retribution's opener (re-pin rulings R15/R16; wowsims's "Move to melee" group): the sequences move1 (Judgement, then
-- Seal of Command) and move2 (Judgement, then Seal of Righteousness), each run once a fight at the pull, are the pack's
-- APL sequences (windows design v6 10.3, Phase 3; they were Lua windows here until L1374). The span they run in is this
-- window (L898): in combat, before the fight's first main-hand swing, which lands on arrival in melee, where wowsims's
-- sequence completes; the priority reads it as `window.before_first_swing.up` in each sequence's condition and in its
-- close line. A Lua window, as Hunter weave and Rogue riposte (ruling 32: it follows an observed game event): the
-- swing is PLAYER_SWING's (lastSwing, plain in combat), where the engine's own swing row (swings.mh_actual) waits for
-- the landed wound's pairing, idle on live (target rows secret). No aura shows this span.
spec:RegisterWindow("before_first_swing", {
    evaluator = function()
        return combat > 0 and lastSwing(1) < combat
    end,
    duration = "combat",
    close_on_false = true,
})

-- Pack from the talents (Engine/Schema/Selectors.lua; after the Hekili classic branch's pack selectors), as wowsims's
-- own Retribution page picks its APL (ui/specs/paladin/retribution/spec.ts: `holyShock` talented, the Holy Shock list):
-- Retribution ahead with Holy Shock taken (wowsims's Holy Shock build is 21/0/30) runs Holy Shock (wowsims.com); any other
-- Retribution build runs the default, Retribution (wowsims.com). A Holy-dominant build stays on Holy.
spec:RegisterSelector(
    "holy_shock",
    { spec = "retribution", pack = "Holy Shock (wowsims.com)" },
    function(tab1, tab2, tab3)
        return tab3 > tab1 and tab3 > tab2 and talent.holy_shock.rank > 0
    end
)

-- (L1808, owner "Setting per line") the health threshold of the packs' Divine Shield (20%) and Lay on Hands (15%)
-- lines (the recipes' `extra`, the def-int-beyond-wowsims review's defaults): a 1-100 slider on every spec
spec:RegisterSetting("divine_shield_health", 20, spec:HealthOption("divine_shield"))
-- DEFX: Divine Protection (full immunity for 6 or 8 s) is a pre-level-34 line, so its slider hides once Divine Shield is known
local protection = spec:HealthOption("divine_protection")
protection.hidden = function()
    return state.action.divine_shield.known == true
end
spec:RegisterSetting("divine_protection_health", 20, protection)
spec:RegisterSetting("lay_on_hands_health", 15, spec:HealthOption("lay_on_hands"))
-- (owner 2026-11-24, X4) a Dwarf's Stoneform in every pack (translator rule 13's defensive racial) at or below
-- Protection Warrior's 50%: the class's own, not a shared setting (rule 25 would put the line in every class's packs),
-- shown to a Dwarf alone (L1839 (b), the race its `known` reads)
local stoneform = spec:HealthOption("stoneform")
stoneform.hidden = function()
    return state.race.dwarf ~= true
end
spec:RegisterSetting("stoneform_health", 50, stoneform)

-- BEGIN generated settings: `make wowsims-settings` writes these lines from tools/wowsims/settings/paladin.lua
-- (edit that file, not these lines; tests/Forever/settings_generated_spec.lua)
local SETTINGS_SECTIONS = {
    pull = { name = L["Before the pull"], desc = L["What the priority casts before the fight starts."] },
    rotation = { name = L["Rotation"], desc = L["When the priority recommends its cooldowns."] },
    seals = { name = L["Seals"], desc = L["Which seals the priority keeps up."] },
}
spec:RegisterSetting("delay_major_cds", 0, {
    type = "range",
    name = L["Delay Major Cooldowns"],
    desc = L["Holds your major cooldowns until this many seconds into the fight."],
    min = 0,
    max = 60,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.rotation,
    unit = "seconds",
}, "retribution")
spec:RegisterSetting("assigned_judgement", "none", {
    type = "select",
    name = L["Assigned {spell:20271}"],
    desc = L["The {spell:20271} your raid assigned you: its seal is cast before the pull and judged on your way in, then you switch to your own seals. None: you open with your own seal."],
    values = { none = L["None"], crusader = "{spell:21082}", light = "{spell:20165}", wisdom = "{spell:20166}" },
    sorting = { "none", "crusader", "light", "wisdom" },
    spells = { crusader = "seal_of_the_crusader", light = "seal_of_light", wisdom = "seal_of_wisdom" },
    width = "full",
    section = SETTINGS_SECTIONS.pull,
}, "retribution")
spec:RegisterSetting("assigned_aura", "retribution", {
    type = "select",
    name = L["Assigned Aura"],
    desc = L["The aura you turn on before the pull."],
    values = {
        retribution = "{spell:7294}",
        devotion = "{spell:465}",
        concentration = "{spell:19746}",
        fire_resistance = "{spell:19891}",
        frost_resistance = "{spell:19888}",
        shadow_resistance = "{spell:19876}",
    },
    sorting = {
        "retribution",
        "devotion",
        "concentration",
        "fire_resistance",
        "frost_resistance",
        "shadow_resistance",
    },
    spells = {
        retribution = "retribution_aura",
        devotion = "devotion_aura",
        concentration = "concentration_aura",
        fire_resistance = "fire_resistance_aura",
        frost_resistance = "frost_resistance_aura",
        shadow_resistance = "shadow_resistance_aura",
    },
    width = "full",
    section = SETTINGS_SECTIONS.pull,
}, "retribution")
spec:RegisterSetting("seal", "both", {
    type = "select",
    name = L["Seal"],
    desc = L["Which seal you keep up. Both: as your talents favour, twisted with {spell:1310735}, otherwise {spell:20375} ({spell:1311606} keeps {spell:20154}). With {spell:1310735}, Retribution twists both whichever you pick."],
    values = { command = "{spell:20375}", righteousness = "{spell:20154}", both = L["Both"] },
    sorting = { "command", "righteousness", "both" },
    spells = { command = "seal_of_command", righteousness = "seal_of_righteousness" },
    width = "full",
    section = SETTINGS_SECTIONS.seals,
    defaults = { ["paladin-holy-shock-wowsims"] = "command" },
}, "retribution")
-- END generated settings

-- The priorities, one a spec, written by `make packs` (tools/make_pack.lua) from APLs/packs.lua and APLs/*.simc; edit
-- those (a wowsims.com pack: its recipe, tools/wowsims/specs/) and run it, never these blocks
-- (tests/Forever/paladin_spec.lua checks they match).
spec:RegisterPack(
    "Retribution (wowsims.com)",
    20261204000,
    [[Hekili:TZvBpoUTr4Fl(l2YnxS9kFnnzXPf4kck6vKUiOoF2Y0s02kREXvuA3Sag(3Ehkzjrsrs926DlqCcqIprYzE4mKZmK8b367w)BRx5IsWRF0CH5pCN5IpVyXI1RsE9iE9QJiNNq7HFeIcG)7)bNe7TnnXlk88gJxIEH4fqM5efmL21x9JqUuXTn1Zp5BHR3kvYKJyN1R(1V(lF9N)2J3hxjY1Ro456IZhhM4OtF3FEtYb85nx(28DrX4NXXN34I3Hs9toV5R)6VCEd85ZB4LsQ3CkciZpI8rUEHZzqWC0rFY8lIyg8hMbc3F6NaLfJcj(WKXf(Dev5EKZBqUUrHtGF8e(vYSZB(zuc6EjGY4F)TFdeYHKKJK7NpFVxYH0T05XCHUofKjGD0N3UD5N)rt3D7(PzGPnoANNpy)rouusMDmgddElkXYb57BN)zBFpsYNOokl6hEgaRnIq82hIDTrPXOZ)RAJ)7SMlxcqpoAtWiF7OD2qFdqHU9E8XE7pKGJsjHycPlsXbrsQMd)EQ7ECaomPuewUEp7fITjh8W(UFYBN1bqLjhM9uy0lHJV8ho6K8flcojXlCpzg3qSZ7sPabKCPDWMNGZ(yNeB1WUi6XJYfnVEZLeRA9rVAtheyNjTtJSJOqzu1BdlSTb7u8ECOZRzTmE020D7eGq6rw9tsIcXWQWG2P8YUxonBud5DmBGFkLGHfg7S374ADx70iZWL41OFb6M9XOmxwpLFLeKOch)iqQV4f6g9s(YZGONXzsp)JZY(ZWSE8iUpaXiWJhzC5BBPMnS9oVyyTnb(4EyetBwrMckYuurMVrkAPGIwkQOLDxrs3DtLLDsKDa2hJPk1OyVYHi)xTjqy5NW5UStYAXl0gIkVhZPQYGe1xduk(I4s7sJFTq(zlF5AaMdJnsI2V3hNnTPcDSHrZ(6PNmA2pX3jf24PqVuBt0zsGXja0t1X5yJrca9uDCY3PLcDQaNCrqXbrHEo2XPY2PN4fGFGjUjMghla97rX2oUKBw8(yXPgzVeCa5M5(9WCNB(GsIqkZ3CZS)2B2pGcGQAOXNFjgLC4t7ICsjxcTxGz(UmJwaP1ItbiVqADs2Xy6pjpu(b4Oay3VFXmZBX67NpPcqCPyltdFb)orr(GCyB4IV4lwgsA0foVcvqF)IP38m9YZiC4nQ3PQ6DOTrwt4ox2KXjiFQPp5fOcn6i9PnpdhI26JDlAvqSLnZxavrRG9SwvxCAvA5x89iRoSrzTbZAd5lWgREb2dl0ByycJO3cyyO3aEIRzRjxuWKtAflDYPW2DYqLrv63l3qjgUJUfAKwqCsjgYvf25quDpdjb580dw3nvZWFtC)CyOq4zA)llBeGF5US5)viW0TitdkYeNVAiBdl3OnsFqQg3ikSbwy79qLU(v5cB2fBESMwhYg)MMunGAnBnFWAjODdHT)fDHBjQWMsy1P2HPmzZ0(KEWYq0S9DAdzb14pn7FUfu5)JcQO4cKHgXo5g3S6tVzAFRmT4)ik2XJeCZS2tZQ86qnBrH66dPRm6yBZbBk9Ys5dCRnt502KSccJola9h)fZQheI()R)Svwmpqx2hOWlFok2cD5rjY4fYeM(oPjvMDjMphjrJCFwN6k6yB0feLYb8N5HPeuy920PvUE3gvVZlgdP9iWcjemubLlRvDQxO)TcaXrWAy1iqwZAHGWaAdgihqWgv1GqE76qrTrWadfpQPvX2LKdyBN4ucYfhZGbjTkhbvsCsrhBw7mHeYcMuxX5XyAsJz9QtQdIH5gfuxF5FVrfM3ngnk7LRTeJ1wtBmNyTHtFOfnHqu(jJ1h(EQcSY1ll5bORH7A1JBmC4R88vd8as0AMRM700ILV(hmD)VPyyFc7dRge5MvbhOX08Bxud4hvG(gUNQR0D4iP8MXx(K0Nh9EDVtPq1u1pLuz9l3lViIMpfTc)q2(srpHzp9ed9ONnuJHKIfFxn5976l6IHFz3m8f2Djfi)EyyQMzfhnG7mc0NlJs5cB)OhSUBbtkcMZOXFGnMYrRn61REghtGEjWUm6buiusOvOB43pMrYTloG1)9cEuX0NvoXEj4yp06vcAADc8VRKx6GorlwAkRkgwXRaEE0uHw5kpTUk7E1RuLTuHYQxAADnoKYxP6(Zk0TSktRR9Hw)kfb)vviqwLPsGWGlGLcIFqbiKxzADu8wubB(obUOwY2aKhPXoNWOzPdzHtRsCmWu4kZH)wNehS)j4JKsRat0t6xyN2IHr1ehTY7w2y5w(s)oVPHvvANJWYwAmvk6U4nDXzBKZsWWk)8CrYI1uZbB2zhCtvg0yPbV11g8X7j5Mbxv)Py48A(ZLT1F23coEpT2TZOKqtDMX6BD505y3klmBMDPYyDS2e5I0jUxQRtSrwxQEwUg3nKmCwkRRmGsAi3nq1s2lll9V4A1cKWqp5UHL68AwwcFDQ1RK1YDxZEImEMQ8)wtriyaalhIzv)lnE))nrGyks(XMqIzNqsp5mnfj)utizzNqspjvnfjWzs4Hct4s1VcIEguZGDHh7j)evmZZQI)OyrmuPQ1PvHKLb3IKGmeY(nMr2T7TMA5JnP71M0)CtsEVP29GtT7fNK9KtzUjX0mQCtSu3MRiKRcDw)tUtrmzRkNsj7UV5rUYEeXYmu5rQra8BEMRSNrSmmMKif4vo1VVQC)(pXoLQkq5T7CNi9X7uDXvmtePveiYOQbrPQBU3o7EP(oXJbuEOl1x(K(BM7JKH5nYX4kkM3hseU4Int8alT8ECAMB59(snvZU83r6Lpu(LpucM3O3NdfC0yDWmmFqHUUf7Q7XUuhOIl1K4j67)w1Q9InEV1nTzvpblgU8BGd6FqKqV5511Lg6k5HE)jIEFsICfyI(TGpF0bFeEyh2qqMAUjVBg((A41EdMS8ljZfiEbM3CbxBxqjPBOMFXlMS1hLONCGV5IdmZWL4DZP5sRfsL0Wlt3ImOLmJVTbtmZFbt1Sjv3JAQq01yqIQmVFKeoTP6gO5gZTnk4HCBmmSmUwTDPF8Yw3taxi5m7PAf3fEzR7jElKxoHQvRVUXl7lwF2OUsm5v6sK9DvHuyfr9f(oz)fjMo3P2ys0VlHFFA8oAfNmoORZ23EHXVlvZlJRplOIDd1dJua(wSprY1b9XXX(1xMmO0KdrW22)j(jpFVZBm(hx(lAVSMx))(d]]
)
spec:RegisterPack(
    "Protection (wowsims.com)",
    20261204001,
    [[Hekili:TZvBVnoUr4Fl(lU2OBTDCItZTyDa2Idf3wCDXbK7ZwMwI2MxKLeePsQlc8V9oK6flskkrk7SBpG9d3EXwsZZZmK6zgsoWRUz1VV6PaedV6RZNn)(BMp7UzZUz1tSJj4vpLG8FgTd(Ji0b4F)T0yg2NrIJoTE0RXVsjhOt8JpmMFNhdJrbCRTjJeY(s0QnnAyAc2hS0N)1p)ZF5RFmPYIREApjiaN)yyQFlO9XtRz7XNwx8Dt3gNIFbNEADaElklKDA9N)TF90A4RpTwYizKPC4PttqHOas00ZWpfLesNwyGjWhMaMoC8haOsrr0qWrcG)oMdnHEAnkiio6Va)XZ4J0jNw)Zig6JnqPr)7V87Gr2Zyj0poD6ocBF2gUxmv5whd2eyo6UnBU9UhMhSD7pnbcRPXBjHqOhjyjDsskgE4ni2Y9XHh9cj72Z(qaHMeIo6Tbhg)6YfZ(az7YI7A2qw8UDH4jGRHJOKxW0HCV2dcbEBi782JrHN(xAM)VUC62qeDVx82gb5bRbXhrzTGIr34QHqk3444mQ32S0JsgDt22TtKV(KG4xJoB7dised(pX1myFmlLSjJFbpuwkscHkdTLGddo)r(n6DGqPKODnB2a8lX93MdhKBZjQSBYZrGd2mKuigYhW1ItMqKHIEMdMiow)PfrX2bPkShHP02qB0ObQa(wP3jHPWZgpC0aX3ML82iJ3vdmolz84Xntzugl2dXyGA4hYOy4r26TZpy5nntBkdLYkUF7NYmiFYO6WvwceaoB6mkF2io4nDytrKapaLKXnpLWGZvgeajvp)0mkkaNEMpnD1lKtLtAkhMoZR3fnT3tLS3l9R3hvRRQw13mfkvDPTX(z0LZTcpl1N(tJQ0vslI7VS4imu6Xb(JXN7X2xWHIpK4Z(0skMXahJoP629YV8WC1HaYlWl(E098qcW16iWWhG3gsPEBYcFfLQYw5xwUFbNhT8oca7lh5kjuAwkopqPIG2GQtu4UUOqEW1l)s2sbU9H517rrbu7c11FIYODo0p2Qkc(aoDhoY)OMuIehKD6Beo9ajwDzGThDaUgF(7Fa5fi(yxdZuwwKhmhxZWcokMiQpXV7WAThVmQA9yTD0q2pVDMEKT3acEGxIqRTVU(zlCXEVrYOmqFTcasIm25XspIfomnom2JC4qweHD0m2Yo4C3CWUWGFJ5Rf1jF88J5QFwLawwfxl7Ro)UEXbB5GUQca55YkeP3G0WGMett)ckfcNMMLWOddWcvBEbxqmKxh7GnXu6Wb5p6eciKZ)CXhFfwToj6MzvxpoJrjby4BkSKgVkke7fE8IeNcUOxf(2ustPpX3EcrHZOum4yzrsp9FKfSdKGJy6YbsgGB98N2lfJcKM2rFLSL5DnSKp8)W(POY5Usp4U04Siynae)NHWDTAEJ8QEoSCjQ(XVaXu2EaOUOvXndvgOuFJOSCkuy5ZyThkmogm6bCigp8vmkHxlg5)IFCwFcX5gRyQN0vQSGhkeEpbh0)OFpbjpiSpgkvSnlA1YzQVcS2RnW5vGTyHTM2TvGDH2Tvop3ABhGPjy(K8CLpRz)vdHnHyXcUeYnPyCq8bj1tL6ABaOI5mhGx1et1GxCzPXHdhuEfsKpcEdKW4Bt6qd6YYAOlQLrahU1dw)xipHGqwTbkRvzTFigb8TRQj5reEGfhoCuXAw4FiebyaRtEhXhsd8M2vsIjuqxOPlb)ngrXtQVZfaFsYsjBpEr0XDqvK5SFbuggJKKdLtdUqnlyTrqsku(HpFGYlitwn3W2y84fTngwSi4hTzrWDKewB7lAUoJQR3(2nmCGScmxZbgoItBSWaTnIWal(ETpef5we1fBrORBrMQbR8I2LxQFn00fcmu(rbf0hMox3HNLLn0(eHUEn5sQXWbKBSo12lwOwuxuO5bue6XLfZlQU7j(XuwVkE59L9nVaHxHb292tIQPhNFnIpPaEpbs3XFzQiAOaGyneEmYb8YzJL9KB18KBN1AGwZ0kHB8)jo1NqpyVtDz8PepnI0C9KoqL5AuzEhHMkefKbgvyOW8PKLVdhuSeJj4iEMYG3kxKN(DOK80zHJGSuoe1RBS(QyK91huD1hKxLJ(gXBxavNwwV)8xdaCyB77y7x51RKhGGLDhKD4WXAtfkptj9KRAPoCvrv32DlV0PI3ObAQMI4XB(XXH8mw1UqkMxyd9tlh1Wf5ZX4g6VnB842IhwWzdv3msp7EjJ4)lFBI9k(IHdASsaRgNSQAhJVcwDWHNnCXojqrBD6nnzrRlwaPbF3LYICzI9WrkVF82zZixKuBRjObOnwqsJzAQ5NRE6fCkfUzLM6jKqzurNeL3anWF(vrNfvesx9pGlvF1TR(6IzLn1YQNoVg4vp5Nsy4ucc(llo60Y9Ayfdyu7a(qnaLxAVRGwTBbCuV1Eu7VBkH4DkiwAE5Ls1ieoUKloAlmHMI8FJ4zmHtTekCqU3aiszW6ncDKYItG)UcbCaP2x03zFP(LGzGCTb(Cwa8hm49nUuqB4wtRj0Yff2JvfYDHFsXfQLFKReu5s1w4E7os9LSZb4MzMcsLNmDD719PNy5bAlGUdLS7xuhA73cgZhGS54N6Tl4xhcF3zl)S(aUDKFQsKL3C9ZL2TrVRZzKliNQAQsW7MfDZ3l94Zf8qvNTHbXQ8iQh6KLJV1pzDbMQYUMgvZ9pXRmUnov7bT40jLN)jyOQUSsu52zMhhShiR8BoBufQB75oFk5UhYUGdRxWtv1y15sV)rTAEpVYmtI3sYTUfNUOJ4xqQoK1NpZcEADWthEvvBfS4pzzNX3J4Y5h31ytBhjVG4DuXBdXTM9L(f76KEMkpUvvZZ1n(NJwjq4PQPm0Dh9UiWM6rNBBEHQTFWi2QTnGW8QI6MmVYMU4giMkQU(ooy0Iw10ccySTWx5UAWiWs9ZGy5LMKoRTkFJwZyJoiSSQ(x)hLDO9eeiRk9DPtaCfFtfKEERISckHT6O(rB3Md7APcbIDuP4IAvk21(CyzxriGvvuOfy7VJkdzhv)n)Q5Pn0bfccOkI0cb6VpBcCvPLsK2O3CenMkR7JC9)B6RdU)ENjLUIg9W2f5yxdF0whF0A3xiOQQ0zjvZ7bKRctDHoMkL0qoc73IcdJ4xLUerWCtkXDTxMU3(ic4ufR712uzQZsei0DnzUE4B9TPsSPsV7mTXRDU1JgO)3(DE8oZBDRPiE3cJvdV20lkA1pKVirP4CFRg12EyraIPegDuQOdNFFxn3cNglu1X7vDLoqQE05i1gH7QVxeUKTLkBrbRVVoMGTgthi3NjUZUo7vMVtnlJWRnLkP8mnD3DVmIk1fncgACNjADzhoWXVjTxt7hpUWrnDMH9wT7cB8gbPmLQRTdY0UXG2Bygb4QjPkb34bCEnq2IZ9CHTBPT2b7uVEY8O9L1fpc2y7UP0UcRTnldhY7TnBvls7g79NVXn)JWFutvvJMFN77hBki9Et5U6u64YAyib2UTTqxUwzdHtbpuZty1uCxAJiZ9rKf1YEVj19UkZ0q)hjSPjX5wtExpQX4FFXpQfR(r3h9JUpYYEdsm7Z1KZoHGfzHnvDGSoPd43rpjX(rph1KJyDph12Sph)z8XYFZCK(D8rWntBbzzSQ(pyp68RP76s5O2VRpczzMyayFmqIFb)mjKCA9O)zXp5zIlV6)b]]
)
spec:RegisterPack(
    "Holy Shock (wowsims.com)",
    20261204000,
    [[Hekili:LVvBVTTnq4Fl5l(fSmzN0SU2GQc0HIH2IUIc4(zjtlrBXgjrprkNfGa)BFh1BMuIIwY2jDZTfO1rK8EE4XZKhVhfNRC(MZmFeh78LRNE9lV66P3mD6uNz8hwJDMTg5DhAf8Hyue8VFGg(W25ZcOE3TD(O7P3ZirmlpA0yrxFiKI8fMBrkjK)XyNfATmBn2Zz2xF3NF37)4xUnbZtils5eASZSaIVpoFCyMNj8UD7CEaE78INnzjnbVbNSDUpEjknKVD(7(6N3ohE825QwjLmrWa2K1OqKpjEIedMGwhYMea93Lj6Uf8ZwG9dhFjGxckMfcZhF4Zub(e225iFFA8q4d3HFGzTD(7rC0TA41O)6JFdmsaNVMD7KjRi8G0fIPYKADDmytG(OBwS4f38QR9xU81wG3nHUKeclbipbrzwRtWWGxG42EOWq38h7gsy8lfRv2IhSbiRlIXiRIX(UO0e02p1y8)I9e9wWdX4UmCi2dMYWhqHxswAZWCojEfZQYUFp1FfochZThgtJXdhCHOVUPR7nynn5Eq8IciRqYEdkHGweIZT6gXYyAOVBcEzcMfKplwNMGTV6YnOWuS9OrJUGJcbJzLrB6sxGQrOyFlCSWs(pwrarhailAFOAd2dtiRc4yAklgZydhpy0OCwvzyLoyDxm9(4bxSiD5Yw6r66Xpc0B)w5rdgjbhHiXS3yF1uGsDXyvDYd8OyVeu2pK3MhLg6dFqTTcmERTrRVYZFCFPG03fRraPwEQHh2F4oSE8ZBQhea(dSMAoIBq9io1iRbx8ufYQjMT0Y6IwlBtFCQYiFu7anhBQAGtxuzPDBjGOfypQiXJbYdo6tbuXFQ2Me2g2NSHeJbAtWH(ITzdGrXdkwNl(H1E83SB)xLH4M3fnMeoQIJZEyVm7UHvy6bLUbfCZTKmSHOhCfdcMQSUHO8ikbtaVlKsGlCWsYkCS3dzTueXRsbPJ2a8zC4ii4W7OUbEv3RMM7fH8oMnWltzyyTDPlSOcNH1jeLgUMvnXtGU5UMMTKDG2FNf0aHxifS69Kyi0n)G5i6gSlN6gbPxGDVwGtEZw1Ab8edUOLMGeVWWEHfTUq4uXUljjI0wGhUsSVKcn0M5HIvvcNXr0yINBsQo3oNeHFRuqmweufH(onX1ZNnyeNUAvioJZImvgm6WMFJnTBGMgiXUqAQRYgxRi(OjavCz5tiyxeuRXh)C4i2LrAdhWzYmu(OZlxs9sz2xFon96XDCkVeHL27pCUeslz6ZO15IZrxI2qt08D1EMnhY)HXNxR3Ij2z0YDakcYxtKT79WwxbfBCLVwxIUAxSeFN3E6JICMfza6wM(C1dyRXy)FDQ11Nnl94)HM4ryrNll8wI)Vz1TSLkLx2deZ380RR3Iy21SWszgzOuFhUpiZYtCdvdIkp2eCLDSlybhs7bRz5NsxdWMTzcvLE3fOHeRXW3vyWzNiyO1axxRMGVw)7ebsOWH1TZaDnBKc1gqx4alabHNTtc9TBIfngHenAPOO2LxWNhGD9ssziFCIeh00QEgiv52YoUF0fEHcecfvpQjWzpEViM1REb39eMpnQjE5pFVaM3T6iQK8NT2c3PKn8tuL3mXkjxqH1Y3h))O1qC3urzxCW3(3PyiaxFfaIO(q640yWYP55J2fLgmDCXGIg1wyGB761DkpktPYIvNLT9toZ2GtyWdRPYL4ogmHyykCdEWxYuCRWj78hoZYPPBUcB1MjoZ8siCmCDeNzpToeNzmoEnRIG5tBaFP5TcBQ7Nm7OCML5JbNKdh(7mXYDMXZwV3bxzqsEVA(DbDoqjsTVy62dQ3tuTmd1SfHY0d(hvcwFOfGQ6oFI)28bpZhNVuuORQo)F50R8AZzFQiEw7nOfDiuSQ3bX3oyEFAKFRJ6VDAfGZOwh9uSJdwdmdkF0lPpozeq((f9tiKwKH7zqhUdo69iuIBVsXD8AXDkdq7L0yNQGYJc0dpqSHICoZeVmcITunCSHI0qYhASFPz0jzNaQxygQDAXDqW1lP8e05MwOJSqD9JjhVeFcE9BTDqEPgE9JuDu6pbYVSgYsvYueTuXejT96hxAkkOa2FVhWsQK8R)itQlxOa8x1ReJlPIS4IYe5WQQ1(0tuWZx3surDjgYVeGo(lSYvt7OVwwhs5j4ZMWBg3)ttl7Q0NXs9zUwFzUO6zA2MlQHmL)K5NQFYrB(PQ7lA6MC)F0bu)8SZNzxlxex(6Mxv)4ZDZ(NnLm)r7CmT1RMQii8ATD4UenpNcKet5UMvHSiQQ1xrHE7p77tS(P)48C1tmsnyrmBp3IvQNnM0SRex9cR(CRS6pgx0UiavVq1wZzxP7Q2YvSur2ZROgU4xuHIx1Ftvk0421IN3u8nDxqENRRlLgp7s4IcD3jwO)qJ2ZZWadk)TuOpi30ksvextJgC2LfFqwpqzMFkunSlv9otWV2bUpQgAQegL2lxUV2XRFQgM79Bj00GZV(7Dqt(COVzcgRyK87Eqti7)RMGjhEZ37GMiEmVBcMkqKUx7GMOFSVCcMkfK2x7anu4OF7e0vvOQyETV2bAI9pbVEcof7eHs5bISd)a(osiz78r)zXV)Azn78V]]
)
spec:RegisterPack(
    "Retribution Seal of Fury (wowsims.com)",
    20261204001,
    [[Hekili:TV1AVTTnx4Fl5lo2OP(wZ6AdQdqFrrX6qFdgM3NLmTeLnBKe9ePINbm0V9DOUzkkkAP4Kw058H2MWlNNh(WdVDoQwtS(lR5Uio26UPJN(2jthF94XtSMZ3TbBnFdY5E0k4hcrbWF)NyEezzmNqdtwmhJ8twq9sw854ODjl6VLULrcydDObdeDDNpf5km)YyIp)lHwl1IeBd2XA(F8XV(Xp9L7Uj6aewZxtCDXz9dZC6c(3KSGVgNSiVSrE0i8d4OKfUypuSppzXh)JVMSakozHzRgtgjyiB0gKpYLeosIHJqB8zJI3AZOrWF8gc)(qap)bxb4hHcz(W41f(zQGpewYcKRln8s4hUhVJnmzXNqC0nA4z)))x(lWiR58nSBgnAfHVoEPyOnsPPdaBcdh01lx(MRF3uxpV3peu)iQhXhMYqocIYgUjcdDEjIpZb57BNvSTpHXVsm3otuWdazTrmgzvi21gfhHs(9A9)vZgP3cql2yZa5ZM6zhrwTMJPXSqmJ1fR4Gy8dC4BXURWb4qEPjM5sEGeITzRjyF3RiEZwdqYxp8(q62WE5)Ygh(hMXWCojCfByLUyN1KsdcmjVEqZ440c7Kzp0TCt37Imtxf3mljdRpANTOtOqxw7quUhfGjG3g8nTbDkAfo0zxAn9UyzSNNcfI3iJpJtdXGxuq7aVS5LdZJIqwdt74vXmm4y4zVYXD2K2HOu31mRjkbAM9gA6u2J0(hSGgiC8PGv3scDPBZCpdOpGtTEwHdt)Dyu37IkfaRXX9UOFEzlfYg22Jeb(2mOWvqpgCCGMQa0uvGM2DG0UOtylBo1oa7JXcq7x4cVM6VZMbB4Dpotj3RRgsOnSz3kCfOkx7wFQP08fBx4b71wy)uVQkvaJHE950vR8XPdBHr71V)XNcgSV)XLVbqRAE4AA0c9tHd7RtHE9VqHd71qHkBhHdOHeh7OyDlB4Ka8TsBcHfBkeG(gCcKJl7CsNesdHJdyVisnlszd6auiQXnkFrSkpsbfahIk23zBeIV(kpQtmlFlRc6uTjdf3xz249bisO4yz7iS4hz3wwaC5rS7RhpC6z1Eysyvzd)YdfYPMdL6d2rUICf8dZ6RPsx4sPcd96XdoR0t5ZdR4wQ94YEPfIDwtRDxC4ACWB6UD2B69mnNOE0Ev0Zq4ra9TZ6RUg7vgrc2EBqB5Jy7XH(0BlxLxrpDOmUzSeTyW5PdzfHWGNzvbdgJ91Q1z3wx)Da3xXRoT0CN5jdEE8MpRMrB494qLyNmjjDA9CxqW)dnYHWcoZed9R3bnO5NY17I0YKcjWqX)wpktZKcPwAbP2nD1UAnc1Q8MQvnYLsT9YJbz6ZSEGQbXkfBcUIg2gSGvroG)r2YifaRxNjuR062aThjcdNyYahye0vfW1vRj4vAFRiqeC6ObgORAJuqPdTHdS1iW5UzsOVEtSOwpKOrdXWCwXse(ASTtumd5IJK4GMA1ZGdw8YIgEC0Lwd7lwdxh40IpkIPTQtWTLWCPb1XlR8JcywZUSsqKBiqZZAExkZxgXibcHndLGxSdzzWYae)7ymm9lhEWaQB6bNGjJZE(Jb7Froa6oPOxErAJR3nMcWMYbt7RD5OYZlUX4n5AyyNo7QoWN2TbUUX90VFJ7dJSIt0RC0E6tc24WTfplyYyj)DPlev92rzs2uT92A(d4ig0kLKFjUxbtKJSkYluWDPjMdhIw6JDT(FwZZKe7SeXL6Jyn3jIWXreK18NfpmR5moEdRKnsYTOez4v1DdcFroPSMxwPfhKfbcf1O1N0AEQclGw0J5cVnGe5UBYDoZZS0QMuXPTvfFSURFpfX2jkqRk8015Ov0JY2irrf)6mJLNsvt2QssIKn4XtsJUK3PBMvbQdzL7rbxNsQNGoVPb6iNYUUXKtpzFcEDDd8QmBEDJuTmjGcK)ffKvD8lyIuw(6gxQNEqbSVTdWEi5FDh5Ajoua(VESTBKiGCo)KH)4VG8yj8tWK3DmMmTtm5rM6rbtEVctK2WR5x4AonJsux5n6zNOknmpCMkqfyhR25CCytvD0vtwlFItBzldrGPyeyoibAIsq7ctGU4eKkTQB93K0kNDtz195jlu)ekKQhS1KqwM(ZxurnQO65XnPI1Yp6lQPg1u9wesBkwWe95f9znXO)KjKhU6rvTQY7AUBI69Mk71bkQ9uj1eFCsz(4mzkrO3QxyuwAF6tU6joR0MSz2C6v)rLF1F0jy9NmVYAHbrOsk7sO(sJg9AFks86JlZRNKR(z7CDZH86UjQpQR5yh9FCXY4Z(KdkBQSz4fOViBLYwz8(ebxt9HYhXl9GI2I0bNf1WY)RaykUHgjSO86z7ZuSbnAUMtRKP47z2tuFUXYeGMQ0GCOlfHve)NGejAs)QKPWMbUljs0K2wnrHnJx3sKyU6lVjHgjV5yEFyQx2efBupT07UjNPwm)28QRtnnMzSRHvogyM63HrDs9y)snm5Vv5BXOoKD)t1W4k5AFhg1r8u(wnSmenEDFgg1r)u)ynS0ev(sgO7ZWqdfo5VwdlnXOV0)x7NHHMfapbFUgw5BdJI5RPWUO)g(EIpjzr)pN))RU0QT(3d]]
)

-- (1.0.0 settings) each priority's stable id: the store keeps its setting values under it, so a renamed pack keeps
-- them. Hand-written, never changed.
spec:RegisterPackIDs({
    ["Retribution (wowsims.com)"] = "paladin-retribution-wowsims",
    ["Protection (wowsims.com)"] = "paladin-protection-wowsims",
    ["Holy Shock (wowsims.com)"] = "paladin-holy-shock-wowsims",
    ["Retribution Seal of Fury (wowsims.com)"] = "paladin-retribution-sof-wowsims",
})

-- The hand-built lists the wowsims.com priorities replaced: a saved choice of one falls back to its spec's default.
spec:RetirePacks({ "Protection", "Retribution" })
