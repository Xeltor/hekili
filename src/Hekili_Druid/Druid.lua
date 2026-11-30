-- Hekili_Druid/Druid.lua
-- The Forever Druid (Balance, Feral, Guardian and an idle Restoration: Hekili:NewClass): the Classic Druid kit with
-- Forever's spell data (ranks, costs, cooldowns, cast times and durations from the Forever DB2 at build 1.60.1.70338,
-- wowdb; energy and mana costs are DB2 points, rage the DB2 cost / 10), Forever's Shifting Power, Berserk, Primal Bite
-- and Lacerate, bear rage per white swing in Bear Form only, Enrage's rage over time, Clearcasting as a cost modifier,
-- forms from the belief's Forms source, the bleeds' misses from the combat log, and the default priorities (the
-- wowsims.com packs). Design:
-- docs/superpowers/specs/2026-10-15-forever-druid-pack.md.
-- Talents: the DB2's 47 Classic nodes plus three placeholders the live export replaces (checkpoint Q1). Only rank 1 of
-- each talent is in the Forever DB2, so a modifier is rank 1's value x the rank (Classic's convention), floored at 0;
-- no cooldown or duration modifier is modelled but Improved Shifting Power's (spec D5); gear: Insect Swarm's Swarming
-- Idol and Grovekeeper Eclipse 5-piece (set_bonus, gear-aware spec).
-- Credits: Hekili (registration API and pack format); the abilities, auras, handlers and `swap_form` are ported from
-- Hekili's Classic profile (origin/classic:Classic/Druid.lua). Ported from Taco Dog Forever
-- (src/TacoDogForever_Druid/): Enrage's 10 + 2/s and Faerie Fire free in form
-- (Bear.lua), and the `form` alias over the forms (Expressions.lua's RegisterForms). The Feral, Guardian and Balance
-- (wowsims.com) priorities translate wowsims/forever's default APLs (MIT, https://github.com/wowsims/forever).

local Facade = Hekili.Client
local C_Spell, UnitClassBase = Facade.C_Spell, Facade.UnitClassBase
local L = Hekili:GetLocale("Hekili_Druid")

if UnitClassBase("player") ~= "DRUID" then
    return
end

local state = Hekili.State
local IsCurrentSpell = C_Spell.IsCurrentSpell
local floor, max, min = math.floor, math.max, math.min

local AQUATIC_FORM, TRAVEL_FORM, CAT_FORM = { 1066 }, { 783 }, { 768 }
local BEAR_FORM, MOONKIN_FORM = { 5487, 9634 }, { 24858 } -- Dire Bear Form is Bear Form's second rank.

local function plain(value)
    if Facade.issecretvalue(value) then
        return nil
    end
    return value
end

local aquaticCue = { action = "aquatic_form", ranks = AQUATIC_FORM }
local catCue = { action = "cat_form", ranks = CAT_FORM }
local bearCue = { action = "bear_form", ranks = BEAR_FORM }
local moonkinCue = { action = "moonkin_form", ranks = MOONKIN_FORM }
local feralCombatCues = { actions = { cat_form = catCue, bear_form = bearCue } }
local pickForm, combatDisplayFormCue

local function inForm(cue)
    local index = plain(Facade.GetShapeshiftForm())
    if index == 0 then
        return false
    end
    if type(index) == "number" then
        local _, _, _, id = Facade.GetShapeshiftFormInfo(index)
        id = plain(id)
        if type(id) == "number" then
            for _, rank in ipairs(cue.ranks) do
                if id == rank then
                    return true
                end
            end
            return false
        end
    end
    return Facade.C_UnitAuras.GetPlayerAuraBySpellID(cue.ranks[1]) ~= nil
end

local function inFeralForm()
    return inForm(bearCue) or inForm(catCue)
end

local function usableFormCue(cue)
    if cue and not inForm(cue) then
        local rank = Facade.KnownRank(cue.ranks)
        if rank > 0 and plain(C_Spell.IsSpellUsable(cue.ranks[rank])) == true then
            return cue
        end
    end
end

local function formCue(specKey)
    return usableFormCue(pickForm(specKey))
end

local function displayFormCue(specKey)
    if Facade.InCombatLockdown() or plain(Facade.UnitAffectingCombat("player")) == true then
        return combatDisplayFormCue(specKey)
    end
    return formCue(specKey)
end

local function holdingTravel()
    if state.combat > 0 or Facade.InCombatLockdown() or plain(Facade.UnitAffectingCombat("player")) == true then
        return false
    end
    if state.buff.travel_form.up or state.buff.aquatic_form.up then
        return true
    end
    return pickForm(state.spec.key) == aquaticCue
        and not state.action.aquatic_form.disabled
        and (inForm(aquaticCue) or usableFormCue(aquaticCue) ~= nil)
end

-- The class kit and its specs (ids the core's: Balance 100111, Feral 100112, Guardian 100113, Restoration 100114).
-- Feral and Guardian ride the Feral Combat tree: its points pick Feral, with Thick Hide 3/3 Guardian (the selector below
-- RegisterTalents); /hekili spec guardian or feral keeps one for the tree.
local recoveryDisplay = {
    upkeep = displayFormCue,
    selfCast = {
        healing_touch = true,
        rejuvenation = true,
        regrowth = true,
        mark_of_the_wild = true,
        thorns = true,
        cure_poison = true,
        abolish_poison = true,
        remove_curse = true,
    },
}
local spec = Hekili:NewClass("DRUID", {
    specs = {
        {
            key = "balance",
            name = L["Balance"],
            tree = 1,
            icon = 136096,
            role = "attack",
            ranged = true,
            package = "Balance (wowsims.com)",
            recoveryDisplay = { upkeep = displayFormCue },
        },
        {
            key = "feral",
            name = L["Feral"],
            tree = 2,
            icon = 132115,
            role = "attack",
            package = "Feral (wowsims.com)",
            supportsLeveling = true,
            recoveryDisplay = recoveryDisplay,
            movement = true, -- the pack reads toggle.movement: the run into melee reaches the damage lines (R8)
            settingsPage = true, -- its Specialization Settings tab is the settings page (the staged roll-out)
        },
        {
            key = "guardian",
            name = L["Guardian"],
            tree = 2,
            icon = 132276,
            role = "tank",
            package = "Guardian (wowsims.com)",
            supportsLeveling = true,
            recoveryDisplay = recoveryDisplay,
            movement = true, -- the pack reads toggle.movement: the run into melee reaches the damage lines (R8)
        },
        { key = "restoration", name = L["Restoration"], tree = 3, icon = 136041, role = "healer", unsupported = true },
    },
    -- the Druid's own GCD (a wait, gcd.max of an off-GCD ability): Cat Form's 1 s strikes, else the spell GCD
    gcd = function()
        return buff.cat_form.up and "totem" or "spell"
    end,
})
if not spec then
    return
end

-- Rank IDs, lowest first (the DB2's), and the per-rank values the DB2 gives.
local CLAW = { 1082, 3029, 5201, 9849, 9850 }
local SHRED = { 5221, 6800, 8992, 9829, 9830 }
local RAKE = { 1822, 1823, 1824, 9904, 1289140 } -- 1289140: Forever's variant
local RIP = { 1079, 9492, 9493, 9752, 9894, 9896, 1289141 }
local FEROCIOUS_BITE = { 1328618, 22568, 22827, 22828, 22829, 31018, 1289142 }
local RAVAGE = { 6785, 6787, 9866, 9867 }
local POUNCE = { 9005, 9823, 9827 }
local POUNCE_BLEED = { 9007, 9824, 9826 }
local COWER = { 8998, 9000, 9892 }
local PROWL = { 5215, 6783, 9913 }
local DASH = { 1850, 9821 }
local SHIFTING_POWER = { 1322605 }
local BERSERK = { 417141 }
local MAUL = { 6807, 6808, 6809, 8972, 9745, 9880, 9881 }
local SWIPE = { 779, 780, 769, 9754, 9908 }
local PRIMAL_BITE = { 407995, 1238069, 1238070, 1238073 } -- Mangle, renamed
local LACERATE = { 1328617, 1328616, 414644, 1235826, 1235827 } -- hotfix 113554: the talent rank 1, rank 2 at 34
local DEMORALIZING_ROAR = { 99, 1735, 9490, 9747, 9898 }
local GROWL = { 6795 }
local BASH = { 5211, 6798, 8983 }
local BASH_STUN = { 2, 3, 4 }
local CHALLENGING_ROAR = { 5209 }
local ENRAGE = { 5229 }
local FRENZIED_REGENERATION = { 22842 }
local FERAL_CHARGE = { 1238122, 16979 } -- the trainer's spell, then the old talent's
local FAERIE_FIRE = { 770, 778, 9749, 9907 }
local FAERIE_FIRE_COST = { 55, 75, 95, 115 }
local WRATH = { 5176, 5177, 5178, 5179, 5180, 6780, 8905, 9912 }
local WRATH_COST = { 10, 20, 40, 50, 70, 80, 100, 120 }
local WRATH_CAST = { 1.5, 1.7, 2, 2, 2, 2, 2, 2 }
-- Eclipse's cut of Starfire's cast by talent rank (DB2 effect 2: -170/-330/-500 ms)
local ECLIPSE_CUT = { 0.17, 0.33, 0.5 }
local STARFIRE = { 2912, 8949, 8950, 8951, 9875, 9876, 25298 }
local STARFIRE_COST = { 95, 135, 180, 230, 275, 315, 340 }
local MOONFIRE = { 8921, 8924, 8925, 8926, 8927, 8928, 8929, 9833, 9834, 9835 }
local MOONFIRE_COST = { 25, 50, 75, 105, 150, 190, 235, 280, 325, 375 }
local INSECT_SWARM = { 5570, 24974, 24975, 24976, 24977 }
local INSECT_SWARM_COST = { 45, 85, 100, 140, 160 }
local HURRICANE = { 16914, 17401, 17402 }
local HURRICANE_COST = { 880, 1180, 1495 }
local ROOTS = { 339, 1062, 5195, 5196, 9852, 9853 }
local ROOTS_COST = { 50, 65, 80, 95, 110, 125 }
local ROOTS_DURATION = { 12, 15, 18, 21, 24, 27 }
local INNERVATE = { 29166 }
local BARKSKIN = { 22812 }
local NATURES_GRASP = { 16689, 16810, 16811, 16812, 16813, 17329 }
local NATURES_GRASP_COST = { 50, 65, 80, 95, 110, 125 }
local MARK_OF_THE_WILD = { 1126, 5232, 6756, 5234, 8907, 9884, 9885 }
local MARK_OF_THE_WILD_COST = { 20, 50, 100, 160, 240, 340, 445 }
local GIFT_OF_THE_WILD = { 21849, 21850 }
local GIFT_OF_THE_WILD_COST = { 900, 1200 }
local THORNS = { 467, 782, 1075, 8914, 9756, 9910 }
local THORNS_COST = { 35, 60, 105, 170, 240, 320 }
local HEALING_TOUCH = { 5185, 5186, 5187, 5188, 5189, 6778, 8903, 9758, 9888, 9889, 25297 }
local HEALING_TOUCH_COST = { 25, 55, 110, 190, 280, 350, 425, 520, 630, 755, 840 }
local HEALING_TOUCH_CAST = { 1.5, 2, 2.5, 3, 3.5, 3.5, 3.5, 3.5, 3.5, 3.5, 3.5 }
local REGROWTH = { 8936, 8938, 8939, 8940, 8941, 9750, 9856, 9857, 9858 }
local REGROWTH_COST = { 70, 125, 170, 210, 250, 305, 370, 445, 525 }
local REJUVENATION = { 774, 1058, 1430, 2090, 2091, 3627, 8910, 9839, 9840, 9841, 25299 }
local REJUVENATION_COST = { 25, 40, 75, 105, 135, 160, 195, 235, 280, 335, 360 }
-- The manual-press Restoration kit (wowsims pin spells_auto_gen.go: cast, cost, cooldown; a cost below 1 is a percent of
-- base mana). Registered so a press costs what it costs and starts its cooldown; no priority recommends them.
local SWIFTMEND = { 18562 }
local WILD_GROWTH = { 408120, 1238214, 1238215 }
local WILD_GROWTH_COST = { 550, 755, 1050 }
local TRANQUILITY = { 740, 8918, 9862, 9863 }
local TRANQUILITY_COST = { 375, 505, 695, 925 }
local REBIRTH = { 20484, 20739, 20742, 20747, 20748 }
local HIBERNATE = { 2637, 18657, 18658 }
local HIBERNATE_COST = { 90, 120, 150 }
local HIBERNATE_DURATION = { 20, 30, 40 }
local SOOTHE_ANIMAL = { 2908, 8955, 9901 }
local SOOTHE_ANIMAL_COST = { 50, 75, 100 }
local ABOLISH_POISON = { 2893 }
local CURE_POISON = { 8946 }
local REMOVE_CURSE = { 2782 }
local REVIVE = { 1237951 }

-- Gear (gear-aware spec §4; r33 section 0): the item and set IDs the pack's set_bonus reads (wowsims/forever at
-- e2842f0a78, db.json). Registered on the kit: every tree reads the same keys.
local GEAR = {
    swarming_idol = 272430, -- 1291061: Insect Swarm +2 s (sim/druid/item_idols.go:72-80)
    -- Grovekeeper Eclipse (set 2114, sim/druid/item_sets.go:31-52): the 4 pieces the game files ship (Trousers,
    -- Grips, Shoulderpads, Stompers); the head and chest join when they ship. 5-piece 1301242: Insect Swarm +3 s.
    grovekeeper_eclipse = { 273884, 273885, 273886, 273887 },
    grovekeeper_eclipse_5pc = 1301242,
    -- Haruspex's Garb (ZG, set 479, db.json setId; sim/druid/item_sets.go:56-73): five items, the 3-piece's hidden aura
    -- 24479 makes Faerie Fire last 5 s longer.
    haruspex = { 19613, 19838, 19839, 19840, 19955 },
    haruspex_3pc = 24479,
}

-- The forms, in `buff.form`'s member order (one is up at a time).
local FORMS = { "cat_form", "bear_form", "moonkin_form", "travel_form", "aquatic_form" }

-- Shifting Power's energy (DB2 1322605 effect 30, base 40) and bear rage per white swing (spec §2.3, D4): the
-- two-hand rate (4.5 a second) x the form's unhasted 2.5 s swing, 11.25 a swing, and a crit doubles it (22.5: wowsims
-- 7c28cfa731 core/rage.go, from Forever combat logs; owner ruling W1 2026-11-02), until checkpoint Q8.
-- The swing is the form's fixed period, not the belief's out-of-combat base read, which holds the pull's form (1.0 s
-- after a Cat pull) through an in-combat shift (GCD kinds design D4; checkpoint G6 reads both forms' speeds).
local SHIFTING_POWER_ENERGY = 40
local BEAR_RAGE_RATE = 4.5
-- Furor's rage into Bear Form (wowsims forms.go furorRageOnEnterBear): 17057's energize, 10, at 20% a rank (17056
-- effect 1): certain at 5/5.
local FUROR_RAGE = 10
local BEAR_SWING = 2.5
-- Primal Fury ("Blood Frenzy" on Forever, DB2 16958; wowsims/forever talents_feral_combat.go): a melee crit of ours in
-- Bear Form gives 16959's 5 rage, always at 2/2 and half the time at 1/2 (wowsims's ladder). At 1/2 the proc is a roll
-- the belief cannot see (owner L1397: no expected gain; Fable L1984): a range, floor none, estimate the mean 2.5, top a
-- whole proc (the swing-paid slot's form, as Unbridled Wrath's). The Cat's combo point on a builder's crit is not
-- declared: combo points are a plain read on Forever.
local PRIMAL_FURY = 5
-- A bear strike's `onCrit` (the belief's own crit, Families/Now.lua): a closure per ability.
local function primalFuryOnCrit()
    return function()
        if buff.bear_form.up then
            local rank = talent.primal_fury.rank
            if rank >= 2 then
                gain(PRIMAL_FURY, "rage")
            elseif rank == 1 then
                gain(PRIMAL_FURY / 2, "rage", PRIMAL_FURY / 2)
            end
        end
    end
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
-- A helper's environment is the file's, so it keeps this local; a pack function's bare `knownRank` is its environment's.
local rankOf = state.knownRank

local function knows(ids)
    return function()
        return rankOf(ids) > 0
    end
end

-- A per-rank value at the highest known rank, else the first rank's (nothing known yet).
local function byRank(values, ids)
    return values[rankOf(ids)] or values[1]
end

-- Moonglow (16845) on its class mask's spells (Wrath, Moonfire, Starfire, Insect Swarm, Hurricane, Entangling Roots,
-- Thorns) and Improved Wrath (16814 effect 1) on Wrath: the DB2's -25% and -50% are the full ranks'. Moonglow's ranks
-- follow wowsims/forever's ladder (spells_auto_gen.go 16845: -8, -17, -25 %; its log: Moonfire 281.25 at 3/3).
local MOONGLOW = { 0.92, 0.83, 0.75 }
local function moonglow(rank)
    return MOONGLOW[rank] or 1
end

-- regen: energy's base rate a second, the belief's from the build until a plain rate read (energy is secret even out
-- of combat): wowsims/forever's 1 energy every 0.1 s (sim/core/energy.go:48-49).
-- refundOnAvoid (energy here, rage below): the share an ability flagged `refundOnAvoid = true` gives back when dodged,
-- parried or missed (wowsims/forever druid/feral.go refundOnMiss and MissRefund: 0.8 where the DB2 flags Discount
-- Power On Miss), Ferocious Bite's too (wowsims e4ef929e54 ferocious_bite.go: 80% of its 35 base energy); not Swipe,
-- Faerie Fire (Feral) or Demoralizing Roar.
-- bear_pause: no energy comes in Bear Form (wowsims forms.go pauseCatEnergy); out of Cat it comes as in Cat, so the
-- pool at a Cat entry is wowsims's stored energy plus 10 a second outside Bear, capped (Furor's share: swap_form).
-- rest = "max": energy rests full out of combat (and the belief skips an out-of-combat regen read of 0). Combo points: a count the game binds to the target (only the current target's is usable), not a pool.
spec:RegisterResource(
    Enum.PowerType.Energy,
    { bear_pause = { aura = "bear_form", mult = 0 } },
    nil,
    { regen = 10, rest = "max", refundOnAvoid = 0.8 }
)
spec:RegisterResource(Enum.PowerType.ComboPoints, nil, nil, { onTarget = true, points = true })

spec:RegisterResource(
    Enum.PowerType.Rage,
    {
        -- Rage per white swing in Bear or Dire Bear Form only (the Warrior's speed rule; Cat and caster swings add
        -- none).
        -- `aura` gates it in both layers (the belief's swing entry, spec §0.3; Hekili's forecast); `stop` too.
        -- A white crit adds one more base swing (without the two-hand factor), as wowsims's, and Primal Fury's rage at 2/2:
        -- `crit`. A yellow crit's Primal Fury is the strikes' `onCrit`.
        -- NAMED GAP (owner 2026-11-07): no `taken` (rage from hits) until CN7 gives the belief its hook; the archived rule
        -- (lane-feralguardian-taken-wip.patch) lifts the Guardian replay 0.632 -> 0.923 but with replay flicker 14.65/min: land it
        -- only with CN7 + CN9, never blind.
        -- shortcut: misses, Natural Reaction and rage from damage taken are unmodelled; the belief's swing-scale
        -- calibration absorbs a steady bias. Upgrade from the combat-log rows once a non-cast `now` exists.
        mainhand = {
            swing = "mainhand",
            aura = "bear_form",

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
                return state.swings.mainhand == 0 or not state.buff.bear_form.up
            end,
            value = function()
                return BEAR_RAGE_RATE * BEAR_SWING
            end,
            -- shortcut: at 1/2 the floor and the estimate book no proc (estimate 2.5 short until the next pin); add a crit
            -- width in core if L1852 (a) needs the mean (L1985)
            crit = function()
                return BEAR_RAGE_RATE * BEAR_SWING + (talent.primal_fury.rank >= 2 and PRIMAL_FURY or 0)
            end,
            -- Primal Fury at 1/2 (a 50% chance): the top allows its rage on a white crit (L1969)
            critMay = function()
                return talent.primal_fury.rank == 1 and PRIMAL_FURY or 0
            end,
        },

        -- Enrage's aura (25503): 2 rage every second for 10 s (DB2: periodic energize 20 every 1000 ms).
        -- No `pausesDecay`: whether Enrage pauses the out-of-combat decay is unverified (checkpoint Q9).
        enrage = {
            aura = "enrage",

            last = function()
                local app = state.buff.enrage.applied
                return app + floor(state.query_time - app)
            end,

            interval = 1,
            value = 2,
        },
    },
    nil,
    {
        -- Out-of-combat rage loss per second: the Warrior's measured 1.25 (its Rage tooltip), until checkpoint Q9 reads
        -- it in Bear Form.
        decay = function()
            return 1.25
        end,
        -- Stepped and front-loaded, as the Warrior's.
        decayInterval = function()
            return 1
        end,
        refundOnAvoid = 0.8, -- the Energy line's note above
    }
)

-- Reflection (17106): 17/33/50% of the spirit regen while casting by rank (wowsims's curve, e5a9cd2a2d).
local REFLECTION = { 0.17, 0.33, 0.5 }

-- Mana: secret even out of combat. A cost below 1 is a percent of base mana (DB2 PowerCostPct: the forms, Shifting
-- Power, Innervate), priced in both layers from `base`: wowsims's 1244 at 60 (its log: Shifting Power and Cat Form
-- 684 = 55%, Innervate 62 = 5%, whole mana rounded down) until the client's cost read teaches the player's own. The
-- five-second rule (C3): spirit regen a second outside it, none inside it, the declared start the out-of-combat read
-- replaces (wowsims/forever's Feral and Balance logs: 2.175 and 2.2 mana a 0.1 s tick outside it, pre-raid gear).
spec:RegisterResource(
    Enum.PowerType.Mana,
    {
        -- Innervate's regen (spirit x 5, all of it while casting) is the shared entry every mana user has
        -- (Hekili_Shared/Shared/Auras.lua), the Druid's own cast included: not declared here (it would count twice).
        -- The Serenity Field trinket's buff (item 272439; DB2 aura 1291103: aura 29 Spirit +72, 15 s; an item's buff any
        -- Druid may wear; the other classes' packs: docs/dev/gaps.md): Spirit +72 raises the spirit regen S = 6.25 +
        -- Spirit/8 by 9 a second, so the part x (S + 9) / S, Spirit the belief's out-of-combat read (druid_balance.log:
        -- 12.61 -> 17.11 a second casting at Spirit 139 and Reflection 3/3, + 0.5 x 9); 1 before that read.
        serenity_field = {
            aura = "serenity_field",
            item = 272439, -- the replay's key: wowsims logs the buff by its item
            spirit = function()
                local _, s = stat("UnitStat", 5)
                return s > 0 and 1 + 9 / (6.25 + s / 8) or 1
            end,
        },
    },
    nil,
    {
        -- the share: Reflection's rank (the belief reads it after its talent walk). shortcut: the seeds are the
        -- unreflected builds' (Feral, Guardian); a Reflection build (wowsims's Balance export, 3/3) starts from them
        -- until the out-of-combat read splits its own parts.
        fsr = {
            spirit = 22,
            mp5 = 0,
            share = function()
                return REFLECTION[talent.reflection.rank] or 0
            end,
        },
        base = 1244, -- wowsims's ExtraClassBaseStats, level 60
        rest = "max", -- mana rests full out of combat
    }
)

-- Talents: { talent tree (1 Balance, 2 Feral Combat, 3 Restoration: the dominant tree picks the spec), rank 1's
-- spell, max rank }: Forever's tree as wowsims/forever's ui/sim/talents/trees/druid.json lists it
-- (tools/wowsims/talents.lua writes it; tests/Forever/talent_trees_spec.lua checks it and the spec detection over it). A
-- key is Classic's where the talent exists there (code reads `talent.<key>.rank`), else the snake_case of the node's
-- name.
spec:RegisterTalents({
    -- Balance (tree 1)
    improved_wrath = { 1, 16814, 5 },
    genesis = { 1, 1223081, 5 },
    moonglow = { 1, 16845, 3 },
    improved_moonfire = { 1, 16821, 2 },
    natures_majesty = { 1, 1223082, 2 },
    natures_reach = { 1, 16819, 2 },
    improved_entangling_roots = { 1, 16918, 3 },
    natures_splendor = { 1, 1223083, 1 },
    insect_swarm = { 1, 5570, 1 },
    vengeance = { 1, 16909, 5 },
    improved_starfire = { 1, 16850, 5 },
    improved_natures_grasp = { 1, 17245, 2 },
    natures_grace = { 1, 16880, 1 },
    eclipse = { 1, 408248, 3 },
    moonfury = { 1, 16896, 5 },
    moonkin_form = { 1, 24858, 1 },
    -- Feral Combat (tree 2)
    ferocity = { 2, 16934, 5 },
    furor = { 2, 17056, 5 }, -- hotfix 113554: moved to Feral Combat
    feline_swiftness = { 2, 17002, 2 },
    feral_instinct = { 2, 16947, 3 },
    brutal_impact = { 2, 16940, 2 },
    thick_hide = { 2, 16929, 3 },
    improved_shred = { 2, 16966, 3 },
    savage_fury = { 2, 16998, 2 },
    feral_charge = { 2, 1238122, 1 },
    sharpened_claws = { 2, 16942, 2 },
    predatory_strikes = { 2, 16972, 3 },
    lacerate = { 2, 1328617, 1 }, -- hotfix 113554: Lacerate's rank 1 is a talent
    predatory_discipline = { 2, 1328613, 1 }, -- hotfix 113554: Bite keeps its extra energy
    primal_fury = { 2, 16958, 2 }, -- "Blood Frenzy" on Forever
    leader_of_the_pack = { 2, 17007, 1 },
    natural_instinct = { 2, 1223242, 2 },
    rend_and_tear = { 2, 1223246, 5 },
    natural_reaction = { 2, 417051, 5 },
    primal_bite = { 2, 407995, 1 },
    shifting_power = { 2, 1322605, 1 },
    -- Restoration (tree 3)
    natures_focus = { 3, 17063, 5 },
    heart_of_the_wild = { 3, 17003, 5 }, -- hotfix 113554: moved to Restoration
    improved_healing_touch = { 3, 17069, 5 },
    reflection = { 3, 17106, 3 },
    natural_shapeshifter = { 3, 16833, 3 },
    subtlety = { 3, 17118, 3 },
    gift_of_nature = { 3, 17104, 5 },
    bloom = { 3, 1328621, 1 },
    tranquil_spirit = { 3, 24968, 5 },
    improved_rejuvenation = { 3, 17111, 3 },
    swiftmend = { 3, 18562, 1 },
    natures_swiftness = { 3, 17116, 1 },
    living_spirit = { 3, 1309631, 3 },
    improved_tranquility = { 3, 17123, 2 },
    improved_regrowth = { 3, 17074, 5 },
    wild_growth = { 3, 408120, 1 },
})

-- Spec and pack from the talents (Engine/Schema/Selectors.lua; after the Hekili classic branch's pack selectors).
-- wowsims's Guardian and Feral builds both spend 32 points in Feral Combat; only Guardian takes Thick Hide (3/3, with
-- Feral Instinct, Lacerate and Primal Bite), so Feral Combat ahead with all of Thick Hide is Guardian (one stray point
-- does not turn a Feral build). Anything else on the tree is Feral (the tree's first spec), unless the player
-- activated Guardian for it.
spec:RegisterSelector("guardian", { spec = "guardian", pack = "Guardian (wowsims.com)" }, function(tab1, tab2, tab3)
    return tab2 > tab1 and tab2 > tab3 and talent.thick_hide.rank >= 3
end)

spec:RegisterGear("swarming_idol", GEAR.swarming_idol)
spec:RegisterGear("grovekeeper_eclipse", unpack(GEAR.grovekeeper_eclipse))
spec:RegisterSetBonus("grovekeeper_eclipse_5pc", GEAR.grovekeeper_eclipse_5pc)
spec:RegisterGear("haruspex", unpack(GEAR.haruspex))
spec:RegisterSetBonus("haruspex_3pc", GEAR.haruspex_3pc)

spec:RegisterAuras({
    feral_autoattacking = { duration = 3600, max_stack = 1 },
    regrowth = { id = 8936, copy = rest(REGROWTH), duration = 21, max_stack = 1 },
    rejuvenation = { id = 774, copy = rest(REJUVENATION), duration = 12, max_stack = 1 },
    serenity_field = { id = 1291103, duration = 15, max_stack = 1 },
    -- The forms are one family (L727, owner: as the seals): the Cooldown Manager's Druid Forms entry says a form is up
    -- or none is, our last form cast says which; the plain shapeshift read (Game/State/Sources/Forms.lua) wins.
    aquatic_form = {
        id = 1066,
        duration = 3600,
        max_stack = 1,
        family = "forms",
    },
    barkskin = {
        id = 22812,
        duration = 15,
        max_stack = 1,
    },
    bash = {
        id = 5211,
        -- 1324487/8/90: the debuff ids the Cooldown Manager's Bash entry links
        copy = { 6798, 8983, 1324487, 1324488, 1324490 },
        duration = function()
            return (BASH_STUN[knownRank(BASH)] or 2) + 0.5 * talent.brutal_impact.rank
        end,
        max_stack = 1,
    },
    bear_form = {
        id = 5487,
        copy = { 9634 },
        duration = 3600,
        max_stack = 1,
        family = "forms",
    },
    berserk = {
        id = 417141,
        duration = 15,
        max_stack = 1,
    },
    -- The Howling Idol's equip aura (272427): "Reduces the cooldown of your Shifting Power ability" (DB2 1291059).
    howling_idol = {
        id = 1291059,
        duration = 3600,
        max_stack = 1,
    },
    -- The Grovekeeper Eclipse 5-piece's hidden aura (1301242): tracked so set_bonus.grovekeeper_eclipse_5pc reads it
    -- (both environments read the belief's record: Facade GetPlayerAuraBySpellID; gear-aware spec §2).
    grovekeeper_eclipse_5pc = {
        id = 1301242,
        duration = 3600,
        max_stack = 1,
    },
    -- The Haruspex's Garb 3-piece's hidden aura (24479): tracked so set_bonus.haruspex_3pc reads it.
    haruspex_3pc = {
        id = 24479,
        duration = 3600,
        max_stack = 1,
    },
    -- The Idol of Ferocity's equip aura (22397; wowsims e4ef929e54 sim/druid/item_idols.go, 27851 "Reduced Claw and Rake
    -- Cost"): Claw and Rake cost 2 less (the cost modifier below; class_items_test.go). The Feral pack branches on it.
    -- Not yet checked in game.
    idol_of_ferocity = {
        id = 27851,
        duration = 3600,
        max_stack = 1,
    },
    -- The Idol of the Dream's equip aura (220606; wowsims e4ef929e54 sim/druid/items.go, 446212 "Improved Rip"): Rip
    -- lasts 2 s longer, its ticks unchanged (rip below; TestIdolOfTheDreamExtendsRipWithoutChangingItsTicks). The Feral
    -- pack branches on it. Not yet checked in game.
    idol_of_the_dream = {
        id = 446212,
        duration = 3600,
        max_stack = 1,
    },
    -- The Wolfshead Helm's equip aura (8345, DB2 17768): Shifting Power +5 energy, Enrage's instant rage +50%
    -- (wowsims/forever sim/druid/items.go; its log gains the aura at 0 s and 45 energy a Shifting Power).
    wolfshead_helm = {
        id = 17768,
        duration = 3600,
        max_stack = 1,
    },
    -- Classic's alias without the other classes' bleeds.
    bleed = {
        alias = { "rake", "rip", "pounce_bleed", "lacerate" },
        aliasType = "debuff",
        aliasMode = "longest",
    },
    cat_form = {
        id = 768,
        duration = 3600,
        max_stack = 1,
        family = "forms",
    },
    challenging_roar = {
        id = 5209,
        duration = 6,
        max_stack = 1,
    },
    -- Omen of Clarity's proc (a passive on Forever): the next covered ability is free (the cost modifier below). It
    -- procs at most once per 10 s (16864's SpellAuraOptions.ProcCategoryRecovery 10000; wowsims ICDMs 10000), the ICD
    -- wowsims names by 16864.
    clearcasting = {
        reapplies = true, -- L451: it comes back on its own
        id = 16870,
        duration = 15,
        max_stack = 1,
        icd = 10,
        icdSpell = 16864,
    },
    -- Poised (passive 1328829, buff 1328827; wowsims dd2fda98b9, hotfix 113351/113578): out of combat at full energy
    -- the next Claw, Rake, Shred, Ravage, Pounce, Rip, Ferocious Bite or Cower costs 10 less (the cost modifier
    -- below). Not yet checked in game.
    poised = {
        id = 1328827,
        duration = 3600,
        max_stack = 1,
    },
    dash = {
        id = 1850,
        copy = rest(DASH),
        duration = 15,
        max_stack = 1,
    },
    demoralizing_roar = {
        id = 99,
        copy = rest(DEMORALIZING_ROAR),
        duration = 30,
        max_stack = 1,
    },
    eclipse = {
        id = 408255,
        copy = { 441260, 408248 }, -- 408248: the talent's CDM item (cooldownID 199506)
        duration = 15,
        max_stack = 4,
    },
    entangling_roots = {
        id = 339,
        copy = rest(ROOTS),
        duration = function()
            return ROOTS_DURATION[knownRank(ROOTS)] or 12
        end,
        max_stack = 1,
    },
    -- The rage entry's aura: 25503 is the 10 s buff, 5229 the cast.
    enrage = {
        id = 25503,
        copy = { 5229 },
        duration = 10,
        tick_time = 1,
        max_stack = 1,
    },
    faerie_fire = {
        id = 770,
        copy = rest(FAERIE_FIRE),
        duration = function() -- the Haruspex's Garb 3-piece: +5 s
            return 40 + (set_bonus.haruspex_3pc > 0 and 5 or 0)
        end,
        max_stack = 1,
    },
    feral_charge_effect = {
        id = 19675,
        copy = { 414923 }, -- the Cooldown Manager's Feral Charge entry links it too
        duration = 4,
        max_stack = 1,
    },
    -- Cat or Bear Form: Faerie Fire's free cost and cooldown.
    feral_form = {
        alias = { "cat_form", "bear_form" },
        aliasType = "buff",
        aliasMode = "first",
    },
    form = {
        alias = FORMS,
        aliasType = "buff",
        aliasMode = "first",
    },
    frenzied_regeneration = {
        id = 22842,
        copy = { 22845 }, -- the buff the Cooldown Manager links
        duration = 10,
        tick_time = 1,
        max_stack = 1,
    },
    -- mark_of_the_wild and gift_of_the_wild are Hekili_Shared/Shared/Auras.lua's: every class carries them (L971).
    growl = {
        id = 6795,
        duration = 3,
        max_stack = 1,
    },
    hurricane = {
        id = 16914,
        -- 1278965/1278968/1278759: the debuff each rank's tick puts on the target (ranks 1-3), the IDs the viewer reports
        copy = { 17401, 17402, 1278965, 1278968, 1278759 },
        duration = 10,
        tick_time = 1,
        max_stack = 1,
        -- off the Cooldown Manager (cdm-facts fix round 1 I3): its item lights at the first tick, about 1 s after the
        -- cast, but the `now` writes the debuff at the cast, so a verdict at cast + W0 would close a landed Hurricane
        cdm = false,
    },
    innervate = {
        id = 29166,
        duration = 20,
        tick_time = 1,
        max_stack = 1,
    },
    insect_swarm = {
        id = 5570,
        copy = rest(INSECT_SWARM),
        duration = function() -- the one expression both environments evaluate (gear-aware spec §5)
            return 12
                + 2 * talent.natures_splendor.rank
                + (set_bonus.swarming_idol > 0 and 2 or 0)
                + (set_bonus.grovekeeper_eclipse_5pc > 0 and 3 or 0) -- Q1: the 5-piece aura, or 5 pieces worn
        end,
        tick_time = 2,
        dot = "debuff", -- Insect Swarm's schedule
        max_stack = 1,
    },
    lacerate = {
        id = 1328617,
        debuffMechanic = "bleed",
        debuffImmuneNPCs = { 114 }, -- Harvest Watcher, verified in WoW Forever.
        copy = { 1328616, 414644, 1235826, 1235827, 414647 }, -- 414647: the viewer's Lacerate (no rank text)
        duration = 15,
        tick_time = 3,
        max_stack = 5,
    },
    -- Maul queued on the next swing (C_Spell.IsCurrentSpell, applied in reset_precast), a full swing long.
    maul = {
        duration = function()
            return state.mainhand_speed
        end,
        max_stack = 1,
    },
    moonfire = {
        id = 8921,
        copy = rest(MOONFIRE),
        duration = function()
            return (knownRank(MOONFIRE) > 1 and 12 or 9) + 3 * talent.natures_splendor.rank
        end,
        tick_time = 3,
        dot = "debuff", -- upstream's aura field (Engine/Sim/State.lua:3302): Moonfire's schedule
        max_stack = 1,
    },
    moonkin_form = {
        id = 24858,
        duration = 3600,
        max_stack = 1,
        family = "forms",
    },
    natures_grace = {
        id = 16886,
        copy = { 16880 }, -- the talent's CDM item (cooldownID 199845)
        duration = 3,
        max_stack = 1,
        reapplies = true, -- L451: wowsims ab0f00e4fc talents_balance.go applyNaturesGrace: a spell crit
    },
    -- The next Wrath is instant (it spends the buff; the pin's flags reach Wrath, not Starfire).
    natures_swiftness = {
        id = 17116,
        duration = 3600,
        max_stack = 1,
    },
    natures_grasp = {
        id = 16689,
        copy = rest(NATURES_GRASP),
        duration = 45,
        max_stack = 1,
    },
    pounce = {
        id = 9005,
        copy = rest(POUNCE),
        duration = function()
            return 2 + 0.5 * talent.brutal_impact.rank
        end,
        max_stack = 1,
    },
    pounce_bleed = {
        id = 9007,
        debuffMechanic = "bleed",
        debuffImmuneNPCs = { 114 }, -- Harvest Watcher, verified in WoW Forever.
        copy = rest(POUNCE_BLEED),
        duration = 18,
        tick_time = 3,
        max_stack = 1,
    },
    -- A stealth: the IsStealthed read puts it up or down (Sources/Forms.lua, C5), so a mob that breaks it takes it down.
    -- shortcut: a Night Elf's Shadowmeld also reads IsStealthed true (unprobed in combat, Rogue Q5): believed prowled.
    prowl = {
        id = 5215,
        copy = rest(PROWL),
        duration = 3600,
        max_stack = 1,
        isStealthed = true,
    },
    rake = {
        id = 1822,
        debuffMechanic = "bleed",
        debuffImmuneNPCs = { 114 }, -- Harvest Watcher, verified in WoW Forever.
        copy = rest(RAKE),
        duration = 9,
        tick_time = 3,
        max_stack = 1,
    },
    rip = {
        id = 1079,
        debuffMechanic = "bleed",
        debuffImmuneNPCs = { 114 }, -- Harvest Watcher, verified in WoW Forever.
        copy = rest(RIP),
        duration = function() -- the Idol of the Dream's 2 s (above)
            return buff.idol_of_the_dream.up and 14 or 12
        end,
        tick_time = 2,
        max_stack = 1,
    },
    thorns = {
        id = 467,
        copy = rest(THORNS),
        duration = 600,
        max_stack = 1,
    },
    travel_form = {
        id = 783,
        duration = 3600,
        max_stack = 1,
        family = "forms",
    },
    -- Auras the Cooldown Manager's buff entries link (cdm fixture, the owner's export): every rank, the pin's durations.
    -- Nothing reads them but the map; Wild Growth's and Abolish Poison's land on the healed ally.
    wild_growth = { id = 408120, copy = { 1238214, 1238215 }, duration = 7, max_stack = 1 },
    tranquility = { id = 740, copy = { 8918, 9862, 9863 }, duration = 10, max_stack = 1 },
    hibernate = {
        id = 2637,
        copy = { 18657, 18658 },
        duration = function()
            return HIBERNATE_DURATION[knownRank(HIBERNATE)] or 20 -- the pin: 20 / 30 / 40 s by rank
        end,
        max_stack = 1,
    },
    soothe_animal = { id = 2908, copy = { 8955, 9901 }, duration = 15, max_stack = 1 },
    abolish_poison = { id = 2893, duration = 8, max_stack = 1 },
    -- Improved Starfire's stun; L451: proc per the spell text at the pin (wowsims ab0f00e4fc talents_balance.go
    -- applyImprovedStarfire: "the chance to stun")
    starfire_stun = { id = 16922, duration = 3, max_stack = 1, reapplies = true },
    leader_of_the_pack = { id = 24932, duration = 3600, max_stack = 1 },
    moonkin_aura = { id = 24907, duration = 3600, max_stack = 1 },
})

-- Clearcasting (16870): aura 108 misc 14 (cost) -100% on the abilities its class masks name (15973374 / 100664659 /
-- 1024 / 142606400 against SpellClassSet 7), so the next one is free; a covered cast whose declared cost is above 0
-- takes the charge. The rank-1 IDs of the covered abilities this file registers (higher ranks resolve through each
-- ability's `copy`), from
--   select distinct o.SpellID, n.Name_lang from SpellClassOptions o join SpellName n on n.ID=o.SpellID
--     join SpellPower p on p.SpellID=o.SpellID where o.SpellClassSet=7 and (p.ManaCost>0 or p.PowerCostPct>0) and not
--     ((o.SpellClassMask_0 & 15973374)=0 and (o.SpellClassMask_1 & 100664659)=0 and (o.SpellClassMask_2 & 1024)=0
--     and (o.SpellClassMask_3 & 142606400)=0)
-- Covered but unregistered: the rune spells. Wild Growth (408120, mask word 1 bit 26) is covered. Not covered: Wrath, Faerie Fire, Cower,
-- Challenging Roar, Mark and Gift of the Wild, Shifting Power. Checkpoint Q6 confirms Primal Bite and Demoralizing Roar
-- (usable at 0 rage with Clearcasting up).
spec:RegisterCostMod({
    aura = "clearcasting",
    pct = -1,
    charges = 1,
    spells = {
        8921,
        2912,
        5570,
        16914,
        5185,
        8936,
        774,
        1082,
        1822,
        5221,
        1079,
        1328618,
        9005,
        6785,
        779,
        6807,
        1328617,
        5211,
        1238122,
        339,
        467,
        16689,
        407995,
        99,
        740,
        18562,
        408120,
    },
})
-- Natural Shapeshifter's -10% a rank on the form costs, percent of base: the cost is rounded whole, then cut
-- unrounded (wowsims mana.go newManaCost, then spell.go ApplyCostModifiers; L1793 item 1).
spec:RegisterCostMod({
    talent = "natural_shapeshifter",
    pct = { -0.1, -0.2, -0.3 },
    spells = { 1066, 5487, 768, 24858, 783, 1322605 },
})

-- Poised (1328827): aura 107 misc 14 -10 flat Energy on the class mask {8622080, 536870912} against SpellClassSet 7 (the
-- eight abilities wowsims's mechanics_test names; rank-1 IDs, the ranks through each ability's `copy`); one charge.
spec:RegisterCostMod({
    aura = "poised",
    flat = -10,
    charges = 1,
    spells = { 1082, 1822, 5221, 6785, 9005, 1079, 1328618, 8998 },
})

-- The Idol of Ferocity (27851): aura 107 misc 14 -2 flat Energy on Claw and Rake (wowsims e4ef929e54
-- class_items_test.go; rank-1 IDs, the ranks through each ability's `copy`).
spec:RegisterCostMod({
    aura = "idol_of_ferocity",
    flat = -2,
    spells = { 1082, 1822 },
})

-- Nature's Grace (16886; wowsims talents_balance.go applyNaturesGrace): its 10% cast speed (effect 0) shortens every
-- spell GCD, and effect 1 cuts the GCD 10% more on its class mask's spells (these, by rank 1 ID). The wowsims Balance
-- log: 1.5 / 1.1 x 0.9 = 1.227 s on the mask, 1.364 s off it (Innervate).
-- shortcut: the cast speed is a modifier because no haste the belief reads holds the 3 s buff; upgrade if a plain
-- in-combat spell haste read is found to include it (the GCD would then take it twice).
spec:RegisterGcdMod({ aura = "natures_grace", pct = 1 / 1.1 - 1 })
spec:RegisterGcdMod({
    aura = "natures_grace",
    pct = -0.1,
    spells = { 339, 467, 770, 774, 1126, 2912, 5176, 5185, 5570, 8921, 8936, 16689, 16914, 21849 },
})

-- wowsims's druidBleedIsActive (wowsims/forever sim/druid/feral.go targetIsBleeding, apl_values.go): Rake, Rip, Lacerate
-- or Pounce's bleed on the target. Its assumeBleedActive (both requests set it) has no in-game reading: the real target.
spec:RegisterStateExpr("druid_bleed_active", function()
    return debuff.rake.up or debuff.rip.up or debuff.lacerate.up or debuff.pounce_bleed.up
end)

spec:RegisterStateExpr("druid_holding_travel", holdingTravel)

spec:RegisterStateExpr("druid_form_intent", function()
    if state.display == "Primary" and state.combat == 0 and state.offset == 0 then
        local cue = formCue(state.spec.key)
        return cue ~= nil and cue.action == state.this_action and state.buff[cue.action].down
    end
    return false
end)

-- Form choice and pulls use the actual assignment, enemy and melee witnesses. A damage
-- display's forced target count cannot establish that a second mob is fighting the party.
local function instanceType()
    local _, instance = Facade.IsInInstance()
    return plain(instance)
end

local function feralField()
    local instance = instanceType()
    return (instance == "none" or instance == "party" or instance == "scenario")
        and plain(Facade.IsInRaid()) == false
        and not state.target.is_dummy
        and not (state.level >= 60 and (state.boss or state.target.is_boss))
end
spec:RegisterStateExpr("feral_field", feralField)

local function groupedInstance()
    local instance = instanceType()
    return (instance == "party" or instance == "raid" or instance == "scenario")
        and (plain(Facade.GetNumGroupMembers()) or 0) > 1
end

-- A party member's control is visible on the affected unit even when our own aura ledger is empty.
local feralCrowdControlled, packAt, swipeAt
do
    local ids = {}
    for _, ranks in ipairs({
        ROOTS,
        HIBERNATE,
        { 118, 12824, 12825, 12826, 1320379, 1324187, 1324188, 1324189 }, -- Polymorph
        { 6770, 2070, 11297, 1324482, 1324483, 1324484 }, -- Sap
        { 2094, 1324477, 1776, 1777, 8629, 11285, 11286, 1324481 }, -- Blind, Gouge
        { 3355, 14308, 14309, 1324500, 1324501, 1324502, 19503, 1324499 }, -- Freezing Trap, Scatter Shot
        { 20066, 1324538, 9484, 9485, 10955, 1324415, 1324420, 1324422 }, -- Repentance, Shackle
        { 5782, 6213, 6215, 1324448, 1324451, 1324453, 710, 18647, 1324462, 1324463, 6358 }, -- Fear, Banish, Seduction
    }) do
        for _, id in ipairs(ranks) do
            ids[id] = true
        end
    end
    local observed, readAt = {}, {}
    spec:RegisterEvent("PLAYER_TARGET_CHANGED", function()
        readAt.target, packAt, swipeAt = nil, nil, nil
    end)
    local function invalidate(_, unit)
        unit = plain(unit)
        if unit then
            readAt[unit], packAt, swipeAt = nil, nil, nil
        end
    end
    spec:RegisterEvent("UNIT_AURA", invalidate)
    spec:RegisterEvent("NAME_PLATE_UNIT_ADDED", invalidate)
    spec:RegisterEvent("NAME_PLATE_UNIT_REMOVED", invalidate)
    feralCrowdControlled = function(unit)
        if not unit then
            return nil
        end
        local now = Facade.GetTime()
        if readAt[unit] ~= now then
            readAt[unit] = now
            observed[unit] = Facade.UnitHasObservedDebuff(unit, ids)
        end
        return observed[unit]
    end
end

local function controlledTarget()
    if state.debuff.hibernate.up or state.debuff.entangling_roots.up then
        return true
    end
    local controlled = feralCrowdControlled("target")
    if controlled ~= nil then
        return controlled
    end
    local plate = Facade.TargetMemoryPlate(Facade.TargetMemoryKey())
    return plate ~= nil and feralCrowdControlled(plate) == true
end

spec:RegisterStateExpr("feral_group_enemy", function()
    return groupedInstance()
        and not holdingTravel()
        and not controlledTarget()
        and Facade.TargetInPlayerCombat() == true
end)

spec:RegisterStateExpr("feral_sustained", function()
    if feralField() then
        return false
    end
    if groupedInstance() then
        return state.feral_group_enemy
    end
    local instance = instanceType()
    return state.target.is_dummy
        or (instance ~= "party" and instance ~= "scenario")
        or Facade.TargetInPlayerCombat() == true
end)

spec:RegisterStateExpr("feral_pull", function()
    if not feralField() or holdingTravel() or controlledTarget() then
        return false
    end
    local engaged = Facade.TargetInPlayerCombat()
    return engaged == true or engaged == false and instanceType() == "none" and (combat == 0 or state.false_start > 0)
end)

local partyUnits = { "party1", "party2", "party3", "party4" }
local function partyHasTank()
    local answer = false
    for _, unit in ipairs(partyUnits) do
        local exists = plain(Facade.UnitExists(unit))
        local role = exists and Facade.GroupRole(unit)
        if role == "TANK" then
            return true
        end
        if exists == nil or exists and not role then
            answer = nil
        end
    end
    return answer
end

local function partyIdle()
    if plain(Facade.UnitAffectingCombat("player")) ~= false then
        return false
    end
    for _, unit in ipairs(partyUnits) do
        local exists = plain(Facade.UnitExists(unit))
        if exists == nil or exists and plain(Facade.UnitAffectingCombat(unit)) ~= false then
            return false
        end
    end
    return true
end

local function groupTank()
    local count = plain(Facade.GetNumGroupMembers())
    if not count or count < 2 then
        return false
    end
    local instance = instanceType()
    if instance ~= "none" and instance ~= "party" and instance ~= "raid" and instance ~= "scenario" then
        return false
    end
    local role = Facade.GroupRole("player")
    if role == "TANK" then
        return true
    end
    return role == "NONE" and instance == "party" and partyHasTank() == false
end

local function targetIntent()
    local exists = plain(Facade.UnitExists("target"))
    if exists ~= true then
        return exists
    end
    local attackable = plain(Facade.UnitCanAttack("player", "target"))
    if attackable ~= true then
        return attackable
    end
    local dead = plain(Facade.UnitIsDead("target"))
    if dead ~= nil then
        return not dead
    end
end

local function targetFacingAway()
    if plain(Facade.UnitExists("targettarget")) == true then
        local attackingUs = plain(Facade.UnitIsUnit("targettarget", "player"))
        if attackingUs ~= nil then
            return not attackingUs
        end
    end
end

local function combatForm(specKey)
    local role = Facade.GroupRole("player")
    if role == "HEALER" then
        return
    end
    if specKey == "balance" then
        return moonkinCue
    end
    if inFeralForm() then
        return
    end
    if groupTank() or specKey == "guardian" and instanceType() == "raid" and role == "NONE" then
        return bearCue
    end
    local knowsCat = Facade.KnownRank(CAT_FORM) > 0
    local catBuilder = Facade.KnownRank(CLAW) > 0
        or role == "DAMAGER"
            and Facade.KnownRank(SHRED) > 0
            and (plain(Facade.GetNumGroupMembers()) or 0) > 1
            and Facade.TargetInPlayerCombat() == true
            and (state.settings.behind or targetFacingAway())
    if not knowsCat or not catBuilder and Facade.KnownRank(BEAR_FORM) > 0 then
        return bearCue
    end
    return catCue
end

local function canShift()
    return plain(Facade.UnitIsDeadOrGhost("player")) == false
        and plain(Facade.IsMounted()) == false
        and plain(Facade.UnitOnTaxi("player")) == false
end

pickForm = function(specKey)
    if
        Facade.InCombatLockdown()
        or plain(Facade.UnitAffectingCombat("player")) ~= false
        or not canShift()
        or Facade.PlayerEatingOrDrinking() ~= false
    then
        return
    end
    local hostile = targetIntent()
    if hostile then
        return combatForm(specKey)
    end
    if hostile == false and plain(Facade.IsSwimming("player")) == true then
        local instance = instanceType()
        if instance ~= "party" and instance ~= "raid" then
            return aquaticCue
        end
    end
end

combatDisplayFormCue = function(specKey)
    if not canShift() or Facade.GroupRole("player") == "HEALER" then
        return
    end
    if specKey == "balance" then
        return targetIntent() == true and usableFormCue(moonkinCue) or nil
    end
    if inFeralForm() then
        return
    end
    if groupTank() then
        return usableFormCue(bearCue)
    end
    if targetIntent() ~= true then
        return
    end
    -- The rotation decides the combat shift when coming from caster or travel form.
    local cat, bear = usableFormCue(catCue), usableFormCue(bearCue)
    return cat and bear and feralCombatCues or cat or bear
end

-- Opening a fresh dungeon pull is a tank decision. Only the selected enemy is eligible,
-- between fights and with the whole party idle. Never reuse this permission for an area attack or taunt.
spec:RegisterStateExpr("feral_tank_opener", function()
    if
        state.offset ~= 0
        or state.combat > 0
        or instanceType() ~= "party"
        or not groupedInstance()
        or not groupTank()
        or (Facade.GroupRole("player") ~= "TANK" and not state.spec.guardian)
        or plain(Facade.C_InstanceEncounter.IsEncounterInProgress()) ~= false
        or not (state.buff.bear_form.up or state.buff.form.down and not state.action.bear_form.known)
        or controlledTarget()
        or Facade.TargetInPlayerCombat() ~= false
        or not partyIdle()
    then
        return false
    end
    return true
end)

spec:RegisterStateExpr("feral_enrage", function()
    if state.feral_sustained and instanceType() ~= "party" then
        return true
    end
    if state.combat > 0 or max(state.rage.lo, state.rage.actual_lo) > 20 then
        return false
    end
    if instanceType() == "party" then
        if not state.feral_tank_opener then
            return false
        end
    elseif not state.feral_pull then
        return false
    end
    local near, far = Facade.LibRangeCheck:GetRange("target")
    near, far = plain(near), plain(far)
    return type(near) == "number" and near >= 5 and type(far) == "number" and far <= 30
end)

spec:RegisterStateExpr("feral_bear_fight", function()
    return state.feral_pull or instanceType() == "party" and not state.target.is_dummy and state.feral_group_enemy
end)

local function bearAreaFight()
    return feralField() or instanceType() == "party" and not state.target.is_dummy and groupedInstance()
end

spec:RegisterStateExpr("feral_maul_allowed", function()
    if buff.frenzied_regeneration.up then
        return false
    end
    if not state.feral_bear_fight then
        return true
    end
    -- A queued Maul also costs the Rage the white swing would have generated.
    local advanced = action.primal_bite.known and not action.primal_bite.disabled
        or action.lacerate.known and not action.lacerate.disabled
    local cleaving = action.swipe_bear.known and not action.swipe_bear.disabled and state.feral_swipe_pack
        or advanced and state.feral_pack and state.feral_area_safe
    if cleaving and state.rage.lo <= 50 then
        return false
    end
    if advanced and state.rage.lo <= 35 then
        return false
    end
    if state.toggle.defensives and action.frenzied_regeneration.known and cooldown.frenzied_regeneration.ready then
        local health = Facade.PlayerHealthFraction()
        if health and health <= 0.25 and state.rage.lo - action.maul.cost < 10 then
            return false
        end
    end
    return true
end)

spec:RegisterStateExpr("feral_bear_burst", function()
    local bite = action.primal_bite
    if
        state.combat == 0
        or not state.feral_bear_contact
        or not buff.bear_form.up
        or buff.berserk.up
        or buff.frenzied_regeneration.up
        or not bite.known
        or bite.disabled
        or state.rage.lo < 2 * bite.cost
        or state.feral_dying
        or plain(C_Spell.IsSpellInRange(bite.id, "target")) ~= true
    then
        return false
    end
    -- Berserk lets successive Bites cleave for 15s. Spend it on a proven pack or durable enemy.
    return state.feral_swipe_pack or state.feral_durable
end)

local spreadAuras = { rake = {}, faerie_fire = {}, lacerate = {} }
for key, family in pairs({ rake = RAKE, faerie_fire = FAERIE_FIRE, lacerate = LACERATE }) do
    for _, id in ipairs(family) do
        spreadAuras[key][id] = true
    end
end

local function pickupMeleeSpell()
    return GROWL[rankOf(GROWL)] or MAUL[rankOf(MAUL)] or PRIMAL_BITE[rankOf(PRIMAL_BITE)] or LACERATE[rankOf(LACERATE)]
end

local function pickupRange(spell, unit, plate)
    if spell then
        local answer = plain(C_Spell.IsSpellInRange(spell, unit))
        if answer == nil and plate then
            answer = plain(C_Spell.IsSpellInRange(spell, plate))
        end
        return answer
    end
end

local function canPickUpWithFaerieFire(unit, guid, now)
    local fire = FAERIE_FIRE[rankOf(FAERIE_FIRE)]
    if not fire or state.action.faerie_fire.disabled or not state.cooldown.faerie_fire.ready then
        return false
    end
    local plate = unit == "target" and Facade.TargetMemoryPlate(Facade.TargetMemoryKey())
    if pickupRange(fire, unit, plate) ~= true or pickupRange(pickupMeleeSpell(), unit, plate) == true then
        return false
    end
    local covered = Facade.UnitHasObservedDebuff(unit, spreadAuras.faerie_fire)
    if covered == nil and plate then
        covered = Facade.UnitHasObservedDebuff(plate, spreadAuras.faerie_fire)
    end
    return covered == false
        and not Facade.DebuffBlocked("faerie_fire", now, guid or plate and Facade.UnitGUID(plate) or "")
end

local recovery = Hekili:NewTankRecovery(spec, {
    specKey = "feral",
    alternateSpecKey = "guardian",
    avoidUnit = feralCrowdControlled,
    canTaunt = function(guid, now, inMelee)
        return inMelee and not Facade.DebuffImmunity("growl", guid or "", now)
    end,
    meleeSpell = pickupMeleeSpell,
    rangeSpell = function()
        return not state.action.faerie_fire.disabled and FAERIE_FIRE[rankOf(FAERIE_FIRE)] or pickupMeleeSpell()
    end,
    usableBuilder = function(guid, now, unit)
        return canPickUpWithFaerieFire(unit, guid, now)
    end,
    classifyCast = function(id)
        if id == GROWL[1] then
            return "rescue"
        end
    end,
})

-- A spell with a five-yard range can narrow a coarse distance bracket. Area spells
-- centered on the Druid cannot measure an individual enemy with their own range check.
local function observedRange(unit)
    local near, far = Facade.LibRangeCheck:GetRange(unit)
    near, far = plain(near), plain(far)
    if type(far) ~= "number" or far > 5 then
        local melee = MAUL[rankOf(MAUL)]
            or GROWL[rankOf(GROWL)]
            or CLAW[rankOf(CLAW)]
            or PRIMAL_BITE[rankOf(PRIMAL_BITE)]
        if melee and plain(C_Spell.IsSpellInRange(melee, unit)) == true then
            return 0, 5
        end
    end
    return near, far
end

local function fightingGroup(unit, victim, threat, attackingPlayer)
    return plain(Facade.UnitAffectingCombat(unit)) == true
        and (type(threat) == "number" or attackingPlayer or plain(Facade.UnitInParty(victim)) == true)
end

local function hostileNPC(unit)
    return plain(Facade.UnitCanAttack("player", unit)) == true
        and plain(Facade.UnitIsDead(unit)) == false
        and plain(Facade.UnitIsPlayer(unit)) == false
end

local function inRadius(unit, radius)
    local _, far = observedRange(unit)
    return type(far) == "number" and far <= radius
end

-- Cache the conservative footprint used by form choice and selecting targets for bleeds.
local packTarget, multiple, clearArea, holdingPack
local function readPack()
    local now, key = Facade.GetTime(), Facade.TargetMemoryKey()
    if packAt == now and packTarget == key then
        return
    end
    packAt, packTarget, multiple, clearArea, holdingPack = now, key, false, false, false
    if Facade.TargetInPlayerCombat() ~= true or controlledTarget() then
        return
    end
    local _, targetRange = observedRange("target")
    if type(targetRange) ~= "number" or targetRange > 10 then
        return
    end
    clearArea, holdingPack = true, true
    for unit, victim in pairs(recovery.plates) do
        local hostile, dead = plain(Facade.UnitCanAttack("player", unit)), plain(Facade.UnitIsDead(unit))
        if hostile ~= false and dead ~= true then
            local near, far = observedRange(unit)
            local same = plain(Facade.UnitIsUnit(unit, "target"))
            if same ~= true and (type(near) ~= "number" or near <= 10) then
                local threat = plain(Facade.UnitThreatSituation("player", unit))
                local attackingPlayer = plain(Facade.UnitIsUnit(victim, "player")) == true
                local engaged = hostile == true
                    and dead == false
                    and plain(Facade.UnitIsPlayer(unit)) == false
                    and fightingGroup(unit, victim, threat, attackingPlayer)
                if not engaged or feralCrowdControlled(unit) == true then
                    clearArea = false
                elseif targetRange <= 5 and same == false and type(far) == "number" and far <= 5 then
                    multiple = true
                end
                if not attackingPlayer or threat ~= 2 and threat ~= 3 then
                    holdingPack = false
                end
            end
        end
    end
end

spec:RegisterStateExpr("feral_pack", function()
    if state.max_targets == 1 or state.toggle.mode == "single" then
        return false
    end
    readPack()
    return multiple
end)
spec:RegisterStateExpr("feral_area_safe", function()
    readPack()
    return clearArea and state.active_dot.hibernate == 0 and state.active_dot.entangling_roots == 0
end)

spec:RegisterStateExpr("feral_held_pack", function()
    return instanceType() == "party"
        and groupTank()
        and state.feral_pack
        and state.feral_area_safe
        and holdingPack
        and recovery.holdingTarget()
end)

local function canSwitchHeldPack()
    return state.offset == 0
        and state.combat > 0
        and state.settings.cycle
        and state.buff.bear_form.up
        and not state.boss
        and not state.target.is_boss
        and state.feral_held_pack
        and recovery.outsideBossEncounter()
end

-- A threat status of 2 means the enemy still attacks us, but another player has more threat.
-- Spend a ready Bite or spare Rage there while the rest of the dungeon pull is under control.
local function selectedThreat()
    local status = plain(Facade.UnitThreatSituation("player", "target"))
    if status == nil then
        local plate = Facade.TargetMemoryPlate(Facade.TargetMemoryKey())
        status = plate and plain(Facade.UnitThreatSituation("player", plate))
    end
    return status
end

local function packThreatAttack(requiredThreat)
    if not canSwitchHeldPack() or selectedThreat() ~= requiredThreat then
        return
    end
    local rage = min(state.rage.lo, state.rage.actual_lo or state.rage.lo)
    local bite, maul = state.action.primal_bite, state.action.maul
    if bite.known and not bite.disabled and state.cooldown.primal_bite.ready and rage >= bite.cost then
        return "primal_bite"
    end
    if maul.known and not maul.disabled and state.buff.maul.down and rage > 50 and state.feral_maul_allowed then
        return "maul"
    end
end

spec:RegisterStateExpr("feral_reinforce_other", function()
    local attack = packThreatAttack(3)
    if not attack or state.feral_dying then
        return false
    end
    local current = Facade.TargetMemoryKey()
    local currentPlate = Facade.TargetMemoryPlate(current)
    for unit, victim in pairs(recovery.plates) do
        if
            recovery.otherPlate(unit, current, currentPlate, Facade.UnitGUID(unit))
            and plain(Facade.UnitThreatSituation("player", unit)) == 2
            and plain(Facade.UnitIsUnit(victim, "player")) == true
            and hostileNPC(unit)
            and plain(Facade.UnitAffectingCombat(unit)) == true
            and plain(Facade.UnitLevel(unit)) ~= -1
            and plain(Facade.UnitClassification(unit)) ~= "worldboss"
            and feralCrowdControlled(unit) == false
        then
            local health = Facade.ObservedUnitHealthFraction(unit)
            local reach = plain(C_Spell.IsSpellInRange(state.action[attack].id, unit))
            if (health == nil or health > 0.25) and (reach == true or reach == nil and inRadius(unit, 5)) then
                return true
            end
        end
    end
    return false
end)

spec:RegisterStateExpr("feral_threat_maul", function()
    return packThreatAttack(2) == "maul" and state.feral_spell_range
end)

local function swipeReach(spell, unit)
    local inRange = spell and plain(C_Spell.IsSpellInRange(spell, unit))
    if inRange ~= nil then
        return inRange
    end
    if inRadius(unit, 5) then
        return true
    end
end

local swipeContact, swipePack
local function readSwipe()
    local now = Facade.GetTime()
    if swipeAt == now then
        return
    end
    swipeAt, swipeContact, swipePack = now, false, false
    if not bearAreaFight() then
        return
    end
    local targetEngaged = Facade.TargetInPlayerCombat()
    if targetEngaged ~= true then
        if plain(Facade.UnitAffectingCombat("player")) ~= true or targetEngaged == nil and not hostileNPC("target") then
            return
        end
    end
    local spell = SWIPE[rankOf(SWIPE)]
    local inRange = swipeReach(spell, "target")
    if inRange == nil then
        local plate = Facade.TargetMemoryPlate(Facade.TargetMemoryKey())
        inRange = plate and swipeReach(spell, plate)
    end
    if inRange ~= true then
        return
    end

    local closePlates, hasAdd, hasFight = 0, false, targetEngaged == true
    for unit, victim in pairs(recovery.plates) do
        if hostileNPC(unit) and swipeReach(spell, unit) == true then
            local same = plain(Facade.UnitIsUnit(unit, "target"))
            if not hasFight and same ~= true then
                local threat = plain(Facade.UnitThreatSituation("player", unit))
                hasFight = fightingGroup(unit, victim, threat, plain(Facade.UnitIsUnit(victim, "player")) == true)
            end
            closePlates = closePlates + 1
            -- Two different plates prove a pack even if the client hides which one is selected.
            hasAdd = hasAdd or same == false or closePlates >= 2
            if hasFight and hasAdd then
                break
            end
        end
    end
    swipeContact, swipePack = hasFight, hasFight and hasAdd
end

spec:RegisterStateExpr("feral_bear_contact", function()
    readSwipe()
    return swipeContact
end)

spec:RegisterStateExpr("feral_swipe_pack", function()
    if state.max_targets == 1 or state.toggle.mode == "single" then
        return false
    end
    readSwipe()
    return swipePack
end)

do
    local bossUnits = { "boss1", "boss2", "boss3", "boss4", "boss5" }

    -- Count only confirmed loose enemies. Other mobs in the Roar footprint do not veto it.
    local function looseForRoar(unit, victim)
        if
            not hostileNPC(unit)
            or not inRadius(unit, 10)
            or plain(Facade.UnitAffectingCombat(unit)) ~= true
            or plain(Facade.UnitLevel(unit)) == -1
            or plain(Facade.UnitClassification(unit)) == "worldboss"
        then
            return false
        end
        local threat = plain(Facade.UnitThreatSituation("player", unit))
        if threat ~= 0 and threat ~= 1 then
            return false
        end
        for _, member in ipairs(partyUnits) do
            if
                plain(Facade.UnitIsUnit(victim, member)) == true
                and plain(Facade.UnitExists(member)) == true
                and plain(Facade.UnitIsPlayer(member)) == true
                and plain(Facade.UnitIsDead(member)) == false
            then
                local role = Facade.GroupRole(member)
                local guid, now = plain(Facade.UnitGUID(unit)), Facade.GetTime()
                return (role == "HEALER" or role == "DAMAGER")
                    and (plain(Facade.UnitAffectingCombat("player")) == true or plain(
                        Facade.UnitAffectingCombat(member)
                    ) == true)
                    and not Facade.DebuffImmunity("growl", guid, now)
                    and not Facade.DebuffImmunity("challenging_roar", guid, now)
            end
        end
    end

    spec:RegisterStateExpr("feral_challenging_roar", function()
        if
            state.offset ~= 0
            or instanceType() ~= "party"
            or not state.OnToggleDisplay("defensives")
            or not state.buff.bear_form.up
            or not groupTank()
            or state.max_targets == 1
            or state.toggle.mode == "single"
            or state.boss
            or state.target.is_boss
            or plain(Facade.C_InstanceEncounter.IsEncounterInProgress()) == true
            or plain(Facade.UnitIsDeadOrGhost("player")) ~= false
            or min(state.rage.lo, state.rage.actual_lo) < state.action.challenging_roar.cost
        then
            return false
        end
        for _, unit in ipairs(bossUnits) do
            if plain(Facade.UnitExists(unit)) == true then
                return false
            end
        end
        local selected = looseForRoar("target", "targettarget")
        local closePlates = 0
        for unit, victim in pairs(recovery.plates) do
            if looseForRoar(unit, victim) then
                closePlates = closePlates + 1
                if closePlates >= 2 or selected and plain(Facade.UnitIsUnit(unit, "target")) == false then
                    return true
                end
            end
        end
        return false
    end)

    -- Two real wounds of at least 10% maximum health within five seconds establish sustained
    -- pressure. A single spike, secret amount or amounts from the preceding pull cannot arm it.
    local previousWound, pressureUntil
    spec:RegisterUnitEvent("UNIT_COMBAT", "player", nil, function(_, _, kind, _, amount)
        if (state.spec.feral or state.spec.guardian) and plain(kind) == "WOUND" and type(plain(amount)) == "number" then
            local maximum = Facade.PlayerHealthMaximum()
            if maximum and amount >= maximum * 0.10 then
                local now = Facade.GetTime()
                if previousWound and now - previousWound <= 5 then
                    pressureUntil = now + 5
                end
                previousWound = now
            end
        end
    end)
    local function clearWounds()
        previousWound, pressureUntil = nil, nil
    end
    spec:RegisterEvent("PLAYER_REGEN_ENABLED", clearWounds)
    spec:RegisterEvent("PLAYER_ENTERING_WORLD", clearWounds)

    spec:RegisterStateExpr("feral_regeneration_pressure", function()
        if
            not pressureUntil
            or Facade.GetTime() >= pressureUntil
            or instanceType() ~= "party"
            or not state.feral_defense
            or not state.feral_group_enemy
            or not groupTank()
            or not recovery.holdingTarget()
            or inRadius("target", 5) ~= true
            or min(state.rage.lo, state.rage.actual_lo) < 30
        then
            return false
        end
        for unit, victim in pairs(recovery.plates) do
            local threat = plain(Facade.UnitThreatSituation("player", unit))
            if
                (threat == 2 or threat == 3)
                and plain(Facade.UnitIsUnit(unit, "target")) == false
                and plain(Facade.UnitIsUnit(victim, "player")) == true
                and plain(Facade.UnitCanAttack("player", unit)) == true
                and plain(Facade.UnitIsDead(unit)) == false
                and plain(Facade.UnitIsPlayer(unit)) == false
                and plain(Facade.UnitAffectingCombat(unit)) == true
                and inRadius(unit, 5) == true
            then
                return true
            end
        end
        return false
    end)
end

local function roarEnemy(unit, victim, held)
    if not hostileNPC(unit) or not inRadius(unit, 10) then
        return false
    end
    local threat = plain(Facade.UnitThreatSituation("player", unit))
    local attackingPlayer = plain(Facade.UnitIsUnit(victim, "player")) == true
    if held and not attackingPlayer and threat ~= 2 and threat ~= 3 then
        return false
    end
    return fightingGroup(unit, victim, threat, attackingPlayer)
end

local function anyRoarEnemy(held)
    if roarEnemy("target", "targettarget", held) then
        return true
    end
    for unit, victim in pairs(recovery.plates) do
        if roarEnemy(unit, victim, held) then
            return true
        end
    end
    return false
end

spec:RegisterStateExpr("feral_defensive_roar", function()
    if not state.toggle.defensives then
        return false
    end
    return instanceType() == "party" and groupTank() and anyRoarEnemy(true)
        or feralField() and instanceType() ~= "party" and state.feral_swipe_pack
end)

spec:RegisterStateExpr("feral_roar_in_combat", function()
    if bearAreaFight() then
        return anyRoarEnemy(false)
    end
    if groupedInstance() then
        return Facade.TargetInPlayerCombat() == true
    end
    local instance = instanceType()
    return state.target.is_dummy
        or instance ~= "party" and instance ~= "scenario"
        or Facade.TargetInPlayerCombat() == true
end)
spec:RegisterStateExpr("feral_damage_enemy", function()
    return (plain(Facade.GetNumGroupMembers()) or 0) > 1
        and Facade.GroupRole("player") == "DAMAGER"
        and (state.feral_group_enemy or state.feral_pull and Facade.TargetInPlayerCombat() == true)
end)

-- Claw works from the front, including the first solo swing. A damage player
-- who skipped Claw can still use Shred when another party member holds the mob.
local function hasCatBuilder()
    local cat, claw, shred = state.action.cat_form, state.action.claw, state.action.shred
    return cat.known
        and not cat.disabled
        and (
            claw.known and not claw.disabled
            or shred.known and not shred.disabled and state.feral_damage_enemy and state.feral_behind
        )
end

local function betweenPulls()
    return state.offset == 0
        and state.combat == 0
        and state.buff.casting.down
        and plain(Facade.UnitIsDeadOrGhost("player")) == false
        and plain(Facade.UnitAffectingCombat("player")) == false
        and plain(Facade.IsMounted()) == false
        and plain(Facade.UnitOnTaxi("player")) == false
        and Facade.PlayerEatingOrDrinking() == false
        and state.buff.prowl.down
end

spec:RegisterStateExpr("feral_sustained_form", function()
    local role = Facade.GroupRole("player")
    if feralField() or holdingTravel() or role == "HEALER" then
        return false
    end
    if not groupedInstance() then
        return true
    end
    -- Dungeons can infer an unassigned role. In a raid or scenario an
    -- unassigned druid starting in caster form can use the pack's own opener.
    return role == "NONE" and instanceType() ~= "party" and buff.feral_form.down
end)
spec:RegisterStateExpr("feral_wants_bear", function()
    local role = Facade.GroupRole("player")
    if buff.cat_form.up or not action.bear_form.known or holdingTravel() or role == "HEALER" then
        return false
    end
    if groupTank() then
        return true
    end
    if not hasCatBuilder() then
        return state.feral_pull or role == "DAMAGER" and state.feral_group_enemy
    end
    return state.feral_pull
        and (role == "NONE" or role == "TANK")
        and state.feral_pack
        and (state.solo or partyHasTank() == false)
end)
spec:RegisterStateExpr("feral_wants_cat", function()
    local role = Facade.GroupRole("player")
    if buff.bear_form.up or role == "HEALER" or not hasCatBuilder() or holdingTravel() or state.feral_wants_bear then
        return false
    end
    local instance = instanceType()
    if instance == "none" then
        return state.feral_pull
    end
    if instance == "raid" or instance == "scenario" then
        return role == "DAMAGER"
            and groupedInstance()
            and (
                state.feral_group_enemy
                or betweenPulls() and plain(Facade.C_InstanceEncounter.IsEncounterInProgress()) == false
            )
    end
    if instance ~= "party" or (role ~= "NONE" and role ~= "DAMAGER") then
        return false
    end
    if state.feral_group_enemy then
        return role == "DAMAGER" or partyHasTank() == true
    end
    -- A damage player can prepare Cat between pulls without selecting or attacking an enemy.
    return betweenPulls()
        and partyHasTank() == true
        and partyIdle()
        and plain(Facade.C_InstanceEncounter.IsEncounterInProgress()) == false
end)
spec:RegisterStateExpr("feral_loose_target", function()
    return state.offset == 0
        and (state.feral_pull or state.feral_group_enemy)
        and groupTank()
        and recovery.looseVictim(GROWL[rankOf(GROWL)]) ~= nil
        and not Facade.DebuffImmunity("growl", Facade.UnitGUID("target"), Facade.GetTime())
end)
spec:RegisterStateExpr("feral_faerie_fire_pickup", function()
    return state.offset == 0
        and state.buff.bear_form.up
        and groupTank()
        and (state.feral_pull or state.feral_group_enemy)
        and recovery.looseVictim() ~= nil
        and canPickUpWithFaerieFire("target", Facade.UnitGUID("target"), Facade.GetTime())
end)
local pickupSpells = { "growl", "primal_bite", "lacerate", "maul" }
local function canMakeMeleePickup(tauntable)
    local rage = min(state.rage.lo, state.rage.actual_lo or state.rage.lo)
    for _, key in ipairs(pickupSpells) do
        local a = state.action[key]
        if
            (key ~= "growl" or tauntable)
            and a.known
            and not a.disabled
            and state.cooldown[key].ready
            and a.cost <= rage
        then
            return true
        end
    end
    return false
end
spec:RegisterStateExpr("feral_recover_threat", function()
    if
        state.offset ~= 0
        or not (state.feral_pull or state.feral_group_enemy)
        or not groupTank()
        or not state.buff.bear_form.up
    then
        return false
    end
    local sample = recovery.evidence()
    return sample
            and sample.other
            and (sample.builder or sample.otherMelee and canMakeMeleePickup(sample.otherTauntable))
        or false
end)

-- A plain spell answer wins. When hidden, a confirmed distance bracket can still prove a
-- supported action is in reach. An unknown interval or one crossing a range boundary cannot.
local meleeActions = {
    auto_attack = true,
    bash = true,
    claw = true,
    ferocious_bite = true,
    lacerate = true,
    maul = true,
    primal_bite = true,
    rake = true,
    ravage = true,
    rip = true,
    shred = true,
    swipe_bear = true,
}
spec:RegisterStateExpr("feral_spell_range", function()
    local key = state.this_action
    local ability = action[key]
    if not ability then
        return false
    end
    local range = plain(C_Spell.IsSpellInRange(ability.id, "target"))
    if range ~= nil then
        return range
    end
    local plate = Facade.TargetMemoryPlate(Facade.TargetMemoryKey())
    if plate and recovery.plates[plate] then
        range = plain(C_Spell.IsSpellInRange(ability.id, plate))
        if range ~= nil then
            return range
        end
    end
    local near, far = Facade.LibRangeCheck:GetRange("target")
    near, far = plain(near), plain(far)
    if not far then
        return false
    end
    if meleeActions[key] then
        return far <= 5
    end
    if key == "faerie_fire" or key == "wrath" or key == "moonfire" then
        return far <= 30
    end
    return key == "feral_charge" and near ~= nil and near >= 8 and far <= 25
end)

spec:RegisterStateExpr("feral_attack_in_range", function()
    if state.feral_sustained then
        return not groupedInstance() or state.feral_spell_range
    end
    return state.feral_pull and state.feral_spell_range
end)

local function targetLife()
    local seconds = state.target.real_ttd
    if seconds < 3600 then
        return seconds - state.offset - state.delay
    end
end

spec:RegisterStateExpr("feral_dying", function()
    local seconds = targetLife()
    if seconds then
        return seconds <= 3
    end
    local health = Facade.TargetHealthUpperFraction()
    return health ~= nil and health <= 0.25
end)

spec:RegisterStateExpr("feral_bleed_worthwhile", function()
    local seconds = targetLife()
    if seconds then
        return seconds >= 6
    end
    return not state.feral_dying
end)

spec:RegisterStateExpr("feral_leveling_rip", function()
    return instanceType() == "none" and (targetLife() or 0) >= 6
end)

local function durableEnemy(unit)
    local kind = plain(Facade.UnitClassification(unit))
    return kind == "elite" or kind == "rareelite" or kind == "worldboss"
end

spec:RegisterStateExpr("feral_durable", function()
    return state.target.is_boss or durableEnemy("target")
end)

spec:RegisterStateExpr("feral_bite_fallback", function()
    return not action.rip.known
        or action.rip.disabled
        or Facade.DebuffImmunity("rip", Facade.UnitGUID("target"), Facade.GetTime()) ~= nil
end)

local function spreadVictim(unit, victim, key)
    if key == "lacerate" then
        local threat = plain(Facade.UnitThreatSituation("player", unit))
        return (threat == 2 or threat == 3) and plain(Facade.UnitIsUnit(victim, "player")) == true
    end
    if key == "rake" then
        -- Preserve the tank's focus when the Cat or a healer draws an add.
        for _, member in ipairs(partyUnits) do
            if plain(Facade.UnitIsUnit(victim, member)) == true and Facade.GroupRole(member) == "TANK" then
                return true
            end
        end
        return false
    end
    return plain(Facade.UnitIsUnit(victim, "player")) == true or plain(Facade.UnitInParty(victim)) == true
end

local function spreadEnemy(unit, victim, key)
    if
        plain(Facade.UnitCanAttack("player", unit)) ~= true
        or plain(Facade.UnitIsDead(unit)) ~= false
        or plain(Facade.UnitIsPlayer(unit)) ~= false
        or plain(Facade.UnitAffectingCombat(unit)) ~= true
        or not spreadVictim(unit, victim, key)
        or feralCrowdControlled(unit) ~= false
    then
        return false
    end
    local inRange = plain(C_Spell.IsSpellInRange(state.action[key].id, unit))
    if inRange == nil then
        local _, far = Facade.LibRangeCheck:GetRange(unit)
        far = plain(far)
        inRange = type(far) == "number" and far <= (key == "faerie_fire" and 30 or 5)
    end
    return inRange == true
end

local function canSpreadTo(unit, victim, key)
    -- An unidentified plate must not borrow the selected mob's immunity or pending cast.
    -- DebuffBlocked uses the selected GUID when its argument is omitted.
    local guid = plain(Facade.UnitGUID(unit)) or ""
    local health = Facade.ObservedUnitHealthFraction(unit)
    return (health == nil or health > 0.25)
        and (key ~= "lacerate" or durableEnemy(unit))
        and (unit ~= "target" or key == "faerie_fire" or state.feral_bleed_worthwhile)
        and spreadEnemy(unit, victim, key)
        and not Facade.DebuffBlocked(key, state.now, guid)
end

local function spreadMissing(unit, victim, key)
    return canSpreadTo(unit, victim, key)
        and Facade.UnitHasObservedDebuff(unit, spreadAuras[key], key ~= "faerie_fire") == false
end

spec:RegisterStateExpr("feral_refresh_other", function()
    local bleed = state.action.lacerate
    if
        not bleed.known
        or bleed.disabled
        or not state.cooldown.lacerate.ready
        or min(state.rage.lo, state.rage.actual_lo or state.rage.lo) < bleed.cost
        or not canSwitchHeldPack()
        or selectedThreat() ~= 3
        or state.feral_dying
    then
        return false
    end
    local current = Facade.TargetMemoryKey()
    local currentPlate = Facade.TargetMemoryPlate(current)
    if not current or type(current) == "number" and not currentPlate then
        return false
    end
    local ids, now, gcd = spreadAuras.lacerate, state.now, state.gcd.max
    local covered, expiry = Facade.UnitHasObservedDebuff("target", ids, true, true)
    -- Allow a GCD on the add and another to return. An uncovered priority elite still gets its own bleed.
    if
        covered == nil
        or covered and (not expiry or expiry <= now + 2 * gcd)
        or not covered and durableEnemy("target")
    then
        return false
    end
    for unit, victim in pairs(recovery.plates) do
        if
            recovery.otherPlate(unit, current, currentPlate, plain(Facade.UnitGUID(unit)))
            and plain(Facade.UnitClassification(unit)) ~= "worldboss"
            and plain(Facade.UnitLevel(unit)) ~= -1
            and canSpreadTo(unit, victim, "lacerate")
        then
            local _, expires = Facade.UnitHasObservedDebuff(unit, ids, true, true)
            if expires and expires > now + state.cooldown.global_cooldown.remains and expires <= now + gcd then
                return true
            end
        end
    end
    return false
end)

local function spreadRole(key)
    if key == "rake" then
        return state.buff.cat_form.up and Facade.GroupRole("player") == "DAMAGER" and state.combo_points.current == 0
    end
    if key == "lacerate" then
        return state.buff.bear_form.up and state.feral_held_pack
    end
    return key == "faerie_fire" and instanceType() == "party" and state.buff.bear_form.up and groupTank()
end

-- The first recommendation must respect live Prowl before the simulated auras catch up.
-- The simulation hook can use the queue slot without exposing it to the resource model.
spec:RegisterHook("IsUsable", function(key)
    if
        key == "faerie_fire"
        and (state.index == 1 or state.offset == 0)
        and Facade.IsStealthed() == true
        and inForm(catCue)
    then
        return false, "would break Prowl"
    end
end)

spec:RegisterHook("CanAcceptCycleTarget", function(key)
    if spreadAuras[key] and state.feral_field then
        return spreadRole(key) and spreadMissing("target", "targettarget", key)
    end
end)

spec:RegisterStateExpr("feral_spread_target", function()
    local key = state.this_action
    if
        state.offset ~= 0
        or state.combat == 0
        or not state.settings.cycle
        or state.max_targets == 1
        or state.toggle.mode == "single"
        or not state.feral_pull
        or (plain(Facade.GetNumGroupMembers()) or 0) <= 1
        or not spreadRole(key)
    then
        return false
    end
    local current = Facade.TargetMemoryKey()
    local currentPlate = Facade.TargetMemoryPlate(current)
    if not current or type(current) == "number" and not currentPlate then
        return false
    end
    if state.cycleInfo.selected then
        return spreadMissing("target", "targettarget", key)
    end
    if
        not spreadEnemy("target", "targettarget", key)
        or Facade.UnitHasObservedDebuff("target", spreadAuras[key], key ~= "faerie_fire") ~= true
    then
        return false
    end
    for unit, victim in pairs(recovery.plates) do
        if
            recovery.otherPlate(unit, current, currentPlate, Facade.UnitGUID(unit)) and spreadMissing(unit, victim, key)
        then
            return true
        end
    end
    return false
end)

spec:RegisterStateExpr("feral_primary", function()
    return state.filter == "none"
end)
spec:RegisterStateExpr("feral_interrupt", function()
    return state.offset == 0
        and state.OnToggleDisplay("interrupts")
        and debuff.casting.up
        and Facade.TargetInPlayerCombat() == true
        and not controlledTarget()
        and (state.combat > 0 or (plain(Facade.GetNumGroupMembers()) or 0) > 1)
        and Facade.TargetCastInterruptible()
        and state.pve_priority_interrupt
end)

spec:RegisterStateExpr("feral_defense", function()
    local instance = instanceType()
    return state.offset == 0
        and (instance == "none" or instance == "party" or instance == "raid" or instance == "scenario")
        and plain(Facade.UnitIsDeadOrGhost("player")) == false
        and plain(Facade.UnitAffectingCombat("player")) == true
        and state.OnToggleDisplay("defensives")
end)

local function healNeedsCaster()
    return plain(Facade.GetCVar("autoUnshift")) ~= "1" and "feral_form" or nil
end

-- Casting a humanoid heal with automatic unshifting enabled leaves the form. A heal on a
-- groupmate has the same form transition; only the actual player's aura proves a self HoT.
local function healEffect(consumesSwiftness)
    return function()
        for i = 1, #FORMS do
            removeBuff(FORMS[i])
        end
        removeBuff("maul")
        if consumesSwiftness then
            removeBuff("natures_swiftness")
        end
    end
end

spec:RegisterStateExpr("feral_prowling", function()
    return action.prowl.known and buff.prowl.up
end)
spec:RegisterStateExpr("feral_behind", function()
    if state.settings.behind then
        return true
    end
    local facingAway = targetFacingAway()
    if facingAway ~= nil then
        return facingAway
    end
    return buff.prowl.up and plain(Facade.UnitAffectingCombat("target")) == false
end)

-- Routine cast-time recovery needs a break between enemies. A hidden target fact
-- cannot establish that the selected unit is harmless.
local function restingTarget()
    return plain(Facade.UnitExists("target")) == false
        or plain(Facade.UnitIsDead("target")) == true
        or plain(Facade.UnitCanAttack("player", "target")) == false
end
spec:RegisterStateExpr("feral_resting_target", restingTarget)

local function preparing()
    return feralField()
        and betweenPulls()
        and (not groupTank() or partyIdle())
        and (
            restingTarget()
            or Facade.TargetInPlayerCombat() == false and Facade.UnitIsUnit("targettarget", "player") ~= true
        )
end
local function selfSpell(key)
    local a = state.action[key]
    return a.known
        and not a.disabled
        and (a.cast_time == 0 or not state.moving)
        and a.cost <= min(state.mana.lo, state.mana.actual_lo or state.mana.lo)
        and Hekili:CanSelfCastHelpfulSpell(a.id)
end
-- Another Druid's Gift covers Mark even before this character learns the group buff.
spec:RegisterStateExpr("feral_mark_missing", function()
    return buff.mark_of_the_wild.down and buff.gift_of_the_wild.down
end)
spec:RegisterStateExpr("feral_prepare_spell", function()
    return preparing() and state.buff.form.down and selfSpell(state.this_action)
end)
spec:RegisterStateExpr("feral_prepare_heal", function()
    return preparing()
        and state.OnToggleDisplay("defensives")
        and selfSpell(state.this_action)
        and (state.buff.form.down or state.buff.feral_form.up and not healNeedsCaster())
end)
spec:RegisterStateExpr("feral_prepare_elite", function()
    if not state.feral_prepare_spell or not state.feral_pull or instanceType() ~= "none" then
        return false
    end
    local kind = plain(Facade.UnitClassification("target"))
    return (kind == "elite" or kind == "rareelite")
        and state.action.bear_form.known
        and state.mana.lo >= state.action.regrowth.cost + state.action.bear_form.cost
end)
spec:RegisterStateExpr("feral_self_dispel", function()
    return state.OnToggleDisplay("defensives")
        and state.buff.form.down
        and selfSpell(state.this_action)
        and (preparing() or state.feral_defense and state.solo and state.feral_pull)
end)
spec:RegisterStateExpr("feral_unshift_heal", function()
    return healNeedsCaster()
        and preparing()
        and state.OnToggleDisplay("defensives")
        and (
            selfSpell("healing_touch")
            or selfSpell("regrowth")
            or selfSpell("rejuvenation") and state.buff.rejuvenation.down
        )
end)
spec:RegisterStateExpr("feral_caster_heal", function()
    return state.feral_defense
        and state.feral_pull
        and state.solo
        and state.buff.form.down
        and not state.action.bear_form.known
        and selfSpell(state.this_action)
end)

-- A shift (Classic's swap_form, Forever's rules): the other forms and a queued Maul go; into Bear all rage is lost,
-- then Furor's 10 at 20% a rank (wowsims forms.go): the sim from its floor, so at 5/5 only (the belief's `now` sets
-- 1-4/5's unseen roll as [0, 10]); into Cat the rage stays (wowsims's Cat Form leaves it: the decay takes it out of
-- combat) and the energy becomes Furor's 20% a rank of the pool (wowsims forms.go restoreCatEnergy; the pool is its
-- stored energy, bear_pause above): none untalented, as the owner's client showed (L586). wowsims keeps the bar on a
-- first entry with nothing stored, its pull only: the belief cannot tell one after a /reload, so every entry takes
-- the share. The forms' `now` write the same lines.
spec:RegisterStateFunction("swap_form", function(form)
    for i = 1, #FORMS do
        removeBuff(FORMS[i])
    end
    removeBuff("maul")
    if form == "bear_form" then
        spend(rage.lo, "rage") -- the sim's floor (border batch 2)
        if talent.furor.rank >= 5 then
            gain(FUROR_RAGE, "rage")
        end
    elseif form == "cat_form" then
        spend(energy.lo * (5 - talent.furor.rank) / 5, "energy") -- keeps rank / 5 of the sim's floor (border batch 2)
    end
    applyBuff(form)
end)

spec:RegisterHook("reset_precast", function()
    -- The form comes from the belief's Forms source (Game/State/Sources/Forms.lua) through the aura walk.
    local maul = knownRank(MAUL)
    if maul > 0 and IsCurrentSpell(MAUL[maul]) then
        applyBuff("maul")
    end
end)

spec:RegisterAbilities({
    auto_attack = {
        id = 6603,
        texture = 135274,
        cooldown = 0,
        gcd = "off",
        startsCombat = true,
        known = knows({ 6603 }),
        nobuff = "feral_autoattacking",
        usable = function()
            return (state.feral_pull or state.feral_group_enemy or state.feral_tank_opener)
                and buff.prowl.down
                and state.feral_spell_range
                and plain(IsCurrentSpell(6603)) == false
        end,
        handler = function()
            applyBuff("feral_autoattacking")
        end,
    },
    recover_threat = {
        name = L["Recover Threat"],
        texture = Hekili.TargetSwapTexture,
        unlisted = true,
        targetSwap = true,
        targetSwapSafe = function()
            if not recovery.safeLanding() then
                return false
            end
            -- Continue through a held mob; on a loose one, confirm the pickup can still be used.
            local melee = pickupMeleeSpell()
            return recovery.holdingTarget()
                or melee and recovery.looseVictim(melee) ~= nil and canMakeMeleePickup(
                    not Facade.DebuffImmunity("growl", Facade.UnitGUID("target"), Facade.GetTime())
                )
                or canPickUpWithFaerieFire("target", Facade.UnitGUID("target"), Facade.GetTime())
        end,
        gcd = "off",
        startsCombat = false,
        usable = function()
            return state.feral_recover_threat or state.feral_reinforce_other or state.feral_refresh_other
        end,
    },
    aquatic_form = {
        id = 1066,
        cast = 0,
        cooldown = 0,
        gcd = "spell",

        spend = function()
            return 0.20
        end,
        spendType = "mana",

        startsCombat = false,
        known = knows(AQUATIC_FORM),
        nobuff = "aquatic_form",

        -- what the cast did to the now-state, in the belief's context (spec §12a)
        now = function()
            for i = 1, #FORMS do
                removeBuff(FORMS[i])
            end
            removeBuff("maul")
            applyBuff("aquatic_form")
        end,

        handler = function()
            swap_form("aquatic_form")
        end,
    },

    barkskin = {
        id = 22812,
        cast = 0,
        cooldown = 60,
        gcd = "spell",

        startsCombat = false,
        known = knows(BARKSKIN),
        toggle = "defensives",

        now = function()
            applyBuff("barkskin")
        end,

        handler = function()
            applyBuff("barkskin")
        end,
    },

    bash = {
        id = 5211,
        copy = rest(BASH),
        cast = 0,
        debuffApplication = "bash",
        cooldown = function()
            return 60 - 15 * talent.brutal_impact.rank -- Brutal Impact 16940 effect 1: -15 / -30 s on Bash
        end,
        gcd = "spell",

        spend = 10,
        spendType = "rage",

        startsCombat = true,
        refundOnAvoid = true, -- wowsims bash.go; DB2 Discount Power On Miss
        known = knows(BASH),
        toggle = "interrupts",
        form = "bear_form",
        priorityInterruptRange = { 0, 5 },
        priorityInterruptStun = true,
        priorityInterruptNeedsKickable = true, -- the Bear priorities require an explicitly interruptible cast
        priorityInterruptBlocked = feralCrowdControlled,

        now = function()
            applyDebuff("target", "bash", (BASH_STUN[knownRank(BASH)] or 2) + 0.5 * talent.brutal_impact.rank)
        end,

        handler = function()
            applyDebuff("target", "bash")
        end,
    },

    bear_form = {
        id = 5487,
        copy = { 9634 },
        cast = 0,
        cooldown = 0,
        gcd = "spell",

        spend = function()
            return 0.55
        end,
        spendType = "mana",

        startsCombat = false,
        known = knows(BEAR_FORM),
        defensives = true,
        nobuff = "bear_form",
        noform = "cat_form",

        usable = function()
            -- Keep the player's current form even in a forecast that leaves it for a heal.
            return not inForm(catCue)
        end,

        now = function()
            for i = 1, #FORMS do
                removeBuff(FORMS[i])
            end
            removeBuff("maul")
            local f = talent.furor.rank -- all rage goes, then Furor's (swap_form): certain at 5/5, a roll below
            -- luacheck: push read globals resetResource (the belief's verb, Families/Now.lua: a `now` only)
            resetResource("rage", f >= 5 and FUROR_RAGE or 0, f > 0 and f < 5 and FUROR_RAGE or 0)
            -- luacheck: pop
            applyBuff("bear_form")
        end,

        handler = function()
            swap_form("bear_form")
        end,
    },

    berserk = {
        id = 417141,
        cast = 0,
        cooldown = 180,
        gcd = "off",

        startsCombat = false,
        known = knows(BERSERK),
        toggle = "cooldowns",
        -- "Requires Cat Form, Bear Form, Dire Bear Form" (DB2 text): whichever is up.
        form = function()
            if buff.bear_form.up then
                return "bear_form"
            end
            return "cat_form"
        end,

        now = function()
            applyBuff("berserk")
            setCooldown("primal_bite", 0) -- Berserk removes Primal Bite's cooldown (DB2 text)
        end,

        handler = function()
            applyBuff("berserk")
            setCooldown("primal_bite", 0)
        end,
    },

    cat_form = {
        id = 768,
        cast = 0,
        cooldown = 0,
        gcd = "spell",

        spend = function()
            return 0.55
        end,
        spendType = "mana",

        startsCombat = false,
        known = knows(CAT_FORM),
        nobuff = "cat_form",
        noform = "bear_form",

        usable = function()
            return not inForm(bearCue)
        end,

        now = function()
            for i = 1, #FORMS do
                removeBuff(FORMS[i])
            end
            removeBuff("maul")
            spend(energy.current * (5 - talent.furor.rank) / 5, "energy") -- Furor (swap_form)
            applyBuff("cat_form")
        end,

        handler = function()
            swap_form("cat_form")
        end,
    },

    challenging_roar = {
        id = 5209,
        expects = "debuff", -- no damage (DB2, wowsims): its ticket takes its own avoid only
        cast = 0,
        cooldown = 600,
        gcd = "spell",

        spend = 15,
        spendType = "rage",

        startsCombat = true,
        known = knows(CHALLENGING_ROAR),
        toggle = "defensives",
        form = "bear_form",

        now = function()
            applyDebuff("target", "challenging_roar")
        end,

        handler = function()
            applyDebuff("target", "challenging_roar")
        end,
    },

    claw = {
        id = 1082,
        copy = rest(CLAW),
        cast = 0,
        cooldown = 0,
        gcd = "totem",

        spend = function()
            return max(0, 45 - talent.ferocity.rank)
        end,
        spendType = "energy",

        startsCombat = true,
        refundOnAvoid = true, -- wowsims claw.go; DB2 Discount Power On Miss
        known = knows(CLAW),
        form = "cat_form",

        -- a builder's point only on a landed hit (wowsims claw.go:13-16): the plain read after the cast proves which
        now = function()
            gain(1, "combo_points")
        end,

        handler = function()
            gain(1, "combo_points")
        end,
    },

    cower = {
        id = 8998,
        copy = rest(COWER),
        cast = 0,
        cooldown = 10,
        gcd = "totem",

        spend = 20,
        spendType = "energy",

        startsCombat = true,
        refundOnAvoid = true, -- wowsims cower.go; DB2 Discount Power On Miss
        known = knows(COWER),
        form = "cat_form",
    },

    dash = {
        id = 1850,
        copy = rest(DASH),
        cast = 0,
        cooldown = 300,
        gcd = "off",

        startsCombat = false,
        known = knows(DASH),
        form = "cat_form",

        now = function()
            applyBuff("dash")
        end,

        handler = function()
            applyBuff("dash")
        end,
    },

    demoralizing_roar = {
        id = 99,
        -- it deals no damage, so its ticket pays its own avoid only, never a Maul's wound in its frame
        expects = "debuff",
        areaDebuff = { aura = "demoralizing_roar", radius = 10, melee = MAUL },
        copy = rest(DEMORALIZING_ROAR),
        cast = 0,
        cooldown = 0,
        gcd = "spell",

        spend = 10,
        spendType = "rage",

        startsCombat = true,
        known = knows(DEMORALIZING_ROAR),
        form = "bear_form",

        now = function()
            applyDebuff("target", "demoralizing_roar")
        end,

        handler = function()
            applyDebuff("target", "demoralizing_roar")
        end,
    },

    -- 10 rage now (DB2 effect 30 base 100), then 2 a second for 10 s from its aura (the rage resource's entry).
    enrage = {
        id = 5229,
        cast = 0,
        cooldown = 60,
        gcd = "off",

        startsCombat = false,
        known = knows(ENRAGE),
        form = "bear_form",

        now = function()
            gain(buff.wolfshead_helm.up and 15 or 10, "rage")
            applyBuff("enrage")
        end,

        handler = function()
            gain(buff.wolfshead_helm.up and 15 or 10, "rage")
            applyBuff("enrage")
        end,
    },

    entangling_roots = {
        id = 339,
        copy = rest(ROOTS),
        cast = function()
            return buff.natures_swiftness.up and 0 or 1.5
        end,
        debuffApplication = "entangling_roots",
        cooldown = 0,
        gcd = "spell",

        spend = function()
            return byRank(ROOTS_COST, ROOTS) * moonglow(talent.moonglow.rank)
        end,
        spendType = "mana",

        startsCombat = true,
        known = knows(ROOTS),
        nobuff = "feral_form",

        now = function()
            removeBuff("natures_swiftness")
            applyDebuff("target", "entangling_roots", ROOTS_DURATION[knownRank(ROOTS)] or 12)
        end,

        handler = function()
            removeBuff("natures_swiftness")
            applyDebuff("target", "entangling_roots")
        end,
    },

    faerie_fire = {
        id = 770,
        expects = "debuff", -- no damage (DB2, wowsims): its ticket takes its own avoid only
        copy = rest(FAERIE_FIRE),
        cast = 0,
        -- Free with a 6 s cooldown in Cat or Bear Form (TDF Bear.lua; checkpoint Q7 confirms).
        cooldown = function()
            return (buff.cat_form.up or buff.bear_form.up) and 6 or 0 -- not the `feral_form` alias: no belief read
        end,
        -- 1 s in Cat Form: the Cat Form passive's GCD mod (wowsims pin spells_auto_gen.go:2014, 3025 effect 4: -500 ms
        -- on this mask); the Bear Form passives (1178, 9635) carry none, so Bear keeps the spell GCD.
        gcd = function()
            return buff.cat_form.up and "totem" or "spell"
        end,

        spend = function()
            if buff.cat_form.up or buff.bear_form.up then
                return 0
            end
            return byRank(FAERIE_FIRE_COST, FAERIE_FIRE)
        end,
        spendType = "mana",

        startsCombat = true,
        known = knows(FAERIE_FIRE),
        noform = function()
            return buff.prowl.up and "cat_form" or nil
        end,

        now = function()
            applyDebuff("target", "faerie_fire")
        end,

        handler = function()
            applyDebuff("target", "faerie_fire")
        end,
    },

    feral_charge = {
        id = 1238122,
        copy = { 16979 },
        -- no damage (DB2, wowsims): its ticket takes its own avoid only. The root lands when the charge arrives: its
        -- Cooldown Manager item lit 863 ms after the cast (L361), so the charge's speed widens the belief's verdict
        -- window for it alone (L450).
        -- shortcut: 21 yd/s, not 25 / 0.863 = 29: that one sample's distance is unknown, and if it was shorter than 25
        -- yd the true speed is lower, so 29 would close a landed full-range root (cdm-facts fix round 1); upgrade with a
        -- probe line pairing the charge's distance with its root's light
        expects = "debuff",
        velocity = 21,
        cast = 0,
        cooldown = 15,
        gcd = "off",

        -- 5 in Bear Form only: the DB2 stance mask (0x91) holds Cat Form too, where a usable answer pinned the floor at
        -- 5 out of combat with the client's bar at 0 (owner 2026-11-12; the poll repeats it every pass). A cost of 0
        -- is no rage rung, and a Cat-Form charge spends no rage.
        spend = function()
            return buff.bear_form.up and 5 or 0
        end,
        spendType = "rage",

        startsCombat = true,
        known = knows(FERAL_CHARGE),
        interrupt = true,
        priorityInterruptRange = { 8, 25 },
        priorityInterruptBlocked = feralCrowdControlled,
        -- A choice, not one form: usable in Cat Form too (above), so no form proof may name it (L2037)
        form = function()
            if buff.bear_form.up then
                return "bear_form"
            end
            return "cat_form"
        end,

        now = function()
            applyDebuff("target", "feral_charge_effect")
        end,

        handler = function()
            applyDebuff("target", "feral_charge_effect")
        end,
    },

    -- Bite converts all the energy left after its cost (DB2 22568 text), Clearcasting's free Bite too.
    ferocious_bite = {
        id = 1328618, -- hotfix 113554: rank 1 at 24 (22568 now rank 2)
        copy = rest(FEROCIOUS_BITE),
        cast = 0,
        cooldown = 0,
        gcd = "totem",

        spend = 35,
        spendType = "energy",
        -- max_energy=1's cap: Bite converts all the energy it has, uncapped (wowsims ferocious_bite.go
        -- `extra := CurrentEnergy()`), so the core's cost-plus-cap clamp at the pool's max means full energy
        excess_cap = function()
            return energy.max
        end,

        startsCombat = true,
        -- wowsims e4ef929e54 ferocious_bite.go refundOnMiss: 80% of the 35 base energy back on an avoid
        refundOnAvoid = true,
        -- ferocious_bite.go:32-40: the extra energy is spent on a landed bite only, so an avoid gives `now`'s spend back
        refundNowOnAvoid = true,
        known = knows(FEROCIOUS_BITE),
        form = "cat_form",

        usable = function()
            return combo_points.current > 0, "requires combo points"
        end,

        -- Predatory Discipline (hotfix 113554, wowsims ferocious_bite.go): the extra energy stays. Spent at the cast;
        -- an avoid gives it back (refundNowOnAvoid). `onLand` would idle it on live (target rows secret).
        now = function()
            if not talent.predatory_discipline.enabled then
                spend(energy.current, "energy")
            end
        end,

        handler = function()
            spend(combo_points.current, "combo_points")
            if not talent.predatory_discipline.enabled then
                spend(energy.lo, "energy") -- the sim's floor (border batch 2)
            end
        end,
    },

    -- Its rage drain is unmodelled: health is secret, and the drain stops at full health.
    frenzied_regeneration = {
        id = 22842,
        cast = 0,
        cooldown = 180,
        gcd = "spell",

        startsCombat = false,
        known = knows(FRENZIED_REGENERATION),
        toggle = "defensives",
        form = "bear_form",

        now = function()
            applyBuff("frenzied_regeneration")
        end,

        handler = function()
            applyBuff("frenzied_regeneration")
        end,
    },

    gift_of_the_wild = {
        id = 21849,
        copy = rest(GIFT_OF_THE_WILD),
        cast = 0,
        cooldown = 0,
        gcd = "spell",

        spend = function()
            return byRank(GIFT_OF_THE_WILD_COST, GIFT_OF_THE_WILD)
        end,
        spendType = "mana",

        startsCombat = false,
        known = knows(GIFT_OF_THE_WILD),
        nobuff = "feral_form",

        now = function()
            applyBuff("gift_of_the_wild")
        end,

        handler = function()
            applyBuff("gift_of_the_wild")
        end,
    },

    growl = {
        id = 6795,
        expects = "debuff", -- no damage (DB2, wowsims): its ticket takes its own avoid only
        cast = 0,
        cooldown = 8,
        gcd = "off",

        startsCombat = true,
        debuffApplication = "growl",
        known = knows(GROWL),
        form = "bear_form",

        now = function()
            applyDebuff("target", "growl")
        end,

        handler = function()
            applyDebuff("target", "growl")
        end,
    },

    healing_touch = {
        id = 5185,
        copy = rest(HEALING_TOUCH),
        cast = function()
            if buff.natures_swiftness.up then
                return 0
            end
            -- Naturalist 17069 effect 0: -0.1 s a rank on Healing Touch (and Wild Growth)
            return byRank(HEALING_TOUCH_CAST, HEALING_TOUCH) - 0.1 * talent.improved_healing_touch.rank
        end,
        cooldown = 0,
        gcd = "spell",

        spend = function()
            -- Tranquil Spirit 24968: -2% a rank on Healing Touch and Tranquility
            return byRank(HEALING_TOUCH_COST, HEALING_TOUCH) * (1 - 0.02 * talent.tranquil_spirit.rank)
        end,
        spendType = "mana",

        startsCombat = false,
        known = knows(HEALING_TOUCH),
        defensives = true,
        nobuff = healNeedsCaster,
        effect = function()
            return healEffect(true)
        end,
    },

    hurricane = {
        id = 16914,
        copy = rest(HURRICANE),
        cast = 10,
        channeled = true,
        cooldown = 0,
        gcd = "spell",

        spend = function()
            return byRank(HURRICANE_COST, HURRICANE) * moonglow(talent.moonglow.rank)
        end,
        spendType = "mana",

        startsCombat = true,
        known = knows(HURRICANE),
        nobuff = "feral_form",
        aura = "hurricane",

        now = function()
            applyDebuff("target", "hurricane")
        end,

        start = function()
            applyDebuff("target", "hurricane")
        end,
    },

    innervate = {
        id = 29166,
        cast = 0,
        cooldown = 360,
        gcd = "spell",

        spend = function()
            return 0.05
        end,
        spendType = "mana",

        startsCombat = false,
        known = knows(INNERVATE),
        toggle = "cooldowns",

        -- From any other form: the client leaves it to cast (Classic's handler, swap_form( "" )); the Feral priority
        -- shifts back after it.
        -- wowsims/forever: castable in Moonkin Form; UNMEASURED on Forever (checkpoint in layout.md)
        now = function()
            for i = 1, #FORMS do
                if FORMS[i] ~= "moonkin_form" then
                    removeBuff(FORMS[i])
                end
            end
            removeBuff("maul")
            applyBuff("innervate")
        end,

        handler = function()
            for i = 1, #FORMS do
                if FORMS[i] ~= "moonkin_form" then
                    removeBuff(FORMS[i])
                end
            end
            removeBuff("maul")
            applyBuff("innervate")
        end,
    },

    insect_swarm = {
        id = 5570,
        expects = "ticks",
        school = "nature", -- its debuff dot aura: 2 s ticks over its duration (talent and gear)
        copy = rest(INSECT_SWARM),
        cast = 0,
        cooldown = 0,
        gcd = "spell",

        spend = function()
            return byRank(INSECT_SWARM_COST, INSECT_SWARM) * moonglow(talent.moonglow.rank)
        end,
        spendType = "mana",

        startsCombat = true,
        known = knows(INSECT_SWARM),
        nobuff = "feral_form",

        now = function()
            applyDebuff("target", "insect_swarm") -- the aura's own duration (talent and gear)
        end,

        handler = function()
            applyDebuff("target", "insect_swarm")
        end,
    },

    lacerate = {
        id = 1328617,
        copy = rest(LACERATE),
        cast = 0,
        cooldown = 0,
        gcd = "spell",

        -- Shredding Attacks: -1 rage a rank, wowsims's (its log: Cost = 13 at 2/3); the DB2 text's ${$m2/-10} reads 6
        -- (m2 = -60; checkpoint Q12)
        spend = function()
            return max(0, 15 - talent.improved_shred.rank)
        end,
        spendType = "rage",

        startsCombat = true,
        refundOnAvoid = true, -- wowsims lacerate.go; DB2 Discount Power On Miss
        onCrit = primalFuryOnCrit(),
        known = knows(LACERATE),
        form = "bear_form",

        now = function()
            applyDebuff("target", "lacerate", 15, min(5, debuff.lacerate.stack + 1))
        end,

        handler = function()
            applyDebuff("target", "lacerate", 15, min(5, debuff.lacerate.stack + 1))
        end,
    },

    mark_of_the_wild = {
        id = 1126,
        copy = rest(MARK_OF_THE_WILD),
        cast = 0,
        cooldown = 0,
        gcd = "spell",

        spend = function()
            return byRank(MARK_OF_THE_WILD_COST, MARK_OF_THE_WILD)
        end,
        spendType = "mana",

        startsCombat = false,
        known = knows(MARK_OF_THE_WILD),
        nobuff = "feral_form",

        now = function()
            applyBuff("mark_of_the_wild")
        end,

        handler = function()
            applyBuff("mark_of_the_wild")
        end,
    },

    maul = {
        id = 6807,
        copy = rest(MAUL),
        cast = 0,
        cooldown = 0,
        gcd = "off",

        spend = function()
            return max(0, 15 - talent.ferocity.rank)
        end,
        spendType = "rage",

        startsCombat = true,
        refundOnAvoid = true, -- wowsims maul.go; DB2 Discount Power On Miss
        onCrit = primalFuryOnCrit(),
        -- The belief: paid at the main hand's next swing, which then brings no rage. Hekili's own simulation pays
        -- at the press (the Warrior's Heroic Strike alike), so the two differ by up to one swing.
        onNextSwing = true,
        known = knows(MAUL),
        form = "bear_form",

        usable = function()
            return not buff.maul.up, "Maul is already queued"
        end,

        handler = function()
            applyBuff("maul")
        end,
    },

    moonfire = {
        id = 8921,
        expects = "instant",
        school = "arcane", -- its debuff dot aura ticks every 3 s, 9 or 12 s by rank
        copy = rest(MOONFIRE),
        cast = 0,
        cooldown = 0,
        gcd = "spell",

        spend = function()
            return byRank(MOONFIRE_COST, MOONFIRE) * moonglow(talent.moonglow.rank)
        end,
        spendType = "mana",

        startsCombat = true,
        known = knows(MOONFIRE),
        nobuff = "feral_form",

        now = function()
            local base = knownRank(MOONFIRE) > 1 and 12 or 9 -- rank 1 lasts 9 s
            applyDebuff("target", "moonfire", base + 3 * talent.natures_splendor.rank)
        end,

        handler = function()
            applyDebuff("target", "moonfire")
        end,
    },

    moonkin_form = {
        id = 24858,
        cast = 0,
        cooldown = 0,
        gcd = "spell",

        spend = function()
            return 0.35
        end,
        spendType = "mana",

        startsCombat = false,
        known = knows(MOONKIN_FORM),
        nobuff = "moonkin_form",

        now = function()
            for i = 1, #FORMS do
                removeBuff(FORMS[i])
            end
            removeBuff("maul")
            applyBuff("moonkin_form")
        end,

        handler = function()
            swap_form("moonkin_form")
        end,
    },

    natures_swiftness = {
        id = 17116,
        cast = 0,
        cooldown = 180,
        cooldownAfter = "natures_swiftness", -- cooldown on event (attribute 0x02000000): it starts when the aura ends
        gcd = "off",

        startsCombat = false,
        known = knows({ 17116 }),
        nobuff = "moonkin_form", -- the pin: the row bars it on Moonkin Form

        now = function()
            applyBuff("natures_swiftness")
        end,

        handler = function()
            applyBuff("natures_swiftness")
        end,
    },

    natures_grasp = {
        id = 16689,
        copy = rest(NATURES_GRASP),
        cast = 0,
        cooldown = 60,
        gcd = "spell",

        spend = function()
            return byRank(NATURES_GRASP_COST, NATURES_GRASP) * moonglow(talent.moonglow.rank)
        end,
        spendType = "mana",

        startsCombat = false,
        known = knows(NATURES_GRASP),
        nobuff = "feral_form",

        now = function()
            applyBuff("natures_grasp")
        end,

        handler = function()
            applyBuff("natures_grasp")
        end,
    },

    pounce = {
        id = 9005,
        copy = rest(POUNCE),
        cast = 0,
        cooldown = 0,
        gcd = "totem",

        spend = 50,
        spendType = "energy",

        startsCombat = true,
        refundOnAvoid = true, -- wowsims pounce.go; DB2 Discount Power On Miss
        known = knows(POUNCE),
        missable = "pounce_bleed",
        buff = "prowl",

        now = function()
            removeBuff("prowl")
            applyDebuff("target", "pounce", 2 + 0.5 * talent.brutal_impact.rank)
            applyDebuff("target", "pounce_bleed")
            gain(1, "combo_points")
        end,

        handler = function()
            removeBuff("prowl")
            applyDebuff("target", "pounce")
            applyDebuff("target", "pounce_bleed")
            gain(1, "combo_points")
        end,
    },

    primal_bite = {
        id = 407995,
        copy = rest(PRIMAL_BITE),
        cast = 0,
        -- 6 s (DB2 category); Berserk (417141, DB2 text) "removes its cooldown": its `now` and handler end the running
        -- one and none starts while it is up (the belief evaluates this in its own context, Families/Casts.lua).
        cooldown = function()
            return buff.berserk.up and 0 or 6
        end,
        gcd = "spell",

        spend = function()
            return max(0, 20 - talent.ferocity.rank)
        end,
        spendType = "rage",

        startsCombat = true,
        refundOnAvoid = true, -- wowsims primal_bite.go; DB2 Discount Power On Miss
        onCrit = primalFuryOnCrit(),
        known = knows(PRIMAL_BITE),
        form = "bear_form",
    },

    prowl = {
        id = 5215,
        copy = rest(PROWL),
        cast = 0,
        cooldown = 10,
        cooldownAfter = "prowl", -- cooldown on event (attribute 0x02000000): it starts when the aura ends
        gcd = "off",

        startsCombat = false,
        known = knows(PROWL),
        form = "cat_form",

        usable = function()
            return combat == 0, "cannot be in combat"
        end,

        now = function()
            applyBuff("prowl")
        end,

        handler = function()
            applyBuff("prowl")
        end,
    },

    rake = {
        id = 1822,
        copy = rest(RAKE),
        cast = 0,
        cooldown = 0,
        gcd = "totem",

        spend = function()
            return max(0, 40 - talent.ferocity.rank)
        end,
        spendType = "energy",

        startsCombat = true,
        refundOnAvoid = true, -- wowsims rake.go; DB2 Discount Power On Miss
        known = knows(RAKE),
        -- a dodged, parried or missed cast leaves no debuff (core: Engine/Schema/Spec/Abilities.lua trackMisses)
        missable = true,
        form = "cat_form",

        now = function()
            applyDebuff("target", "rake")
            gain(1, "combo_points")
        end,

        handler = function()
            applyDebuff("target", "rake")
            gain(1, "combo_points")
        end,
    },

    ravage = {
        id = 6785,
        copy = rest(RAVAGE),
        cast = 0,
        cooldown = 0,
        gcd = "totem",

        spend = 60,
        spendType = "energy",

        startsCombat = true,
        refundOnAvoid = true, -- wowsims ravage.go; DB2 Discount Power On Miss
        known = knows(RAVAGE),
        buff = "prowl",

        now = function()
            removeBuff("prowl")
            gain(1, "combo_points")
        end,

        handler = function()
            removeBuff("prowl")
            gain(1, "combo_points")
        end,
    },

    regrowth = {
        id = 8936,
        copy = rest(REGROWTH),
        cast = function()
            return buff.natures_swiftness.up and 0 or 2
        end,
        cooldown = 0,
        gcd = "spell",

        spend = function()
            return byRank(REGROWTH_COST, REGROWTH)
        end,
        spendType = "mana",

        startsCombat = false,
        known = knows(REGROWTH),
        defensives = true,
        nobuff = healNeedsCaster,
        effect = function()
            return healEffect(true)
        end,
    },

    rejuvenation = {
        id = 774,
        copy = rest(REJUVENATION),
        cast = 0,
        cooldown = 0,
        gcd = "spell",

        spend = function()
            return byRank(REJUVENATION_COST, REJUVENATION)
        end,
        spendType = "mana",

        startsCombat = false,
        known = knows(REJUVENATION),
        defensives = true,
        nobuff = healNeedsCaster,
        effect = function()
            return healEffect(false)
        end,
    },

    rip = {
        id = 1079,
        debuffApplication = "rip",
        copy = rest(RIP),
        cast = 0,
        cooldown = 0,
        gcd = "totem",

        spend = 30,
        spendType = "energy",

        startsCombat = true,
        expects = "debuff", -- no direct damage (wowsims rip.go: CalcAndDealOutcome): a white wound in its frame is never its
        refundOnAvoid = true, -- wowsims rip.go; DB2 Discount Power On Miss
        known = knows(RIP),
        missable = true,
        form = "cat_form",

        usable = function()
            return combo_points.current > 0, "requires combo points"
        end,

        now = function()
            applyDebuff("target", "rip")
        end,

        handler = function()
            applyDebuff("target", "rip")
            spend(combo_points.current, "combo_points")
        end,
    },

    -- Forever's Tiger's Fury replacement: 55% of base mana into 40 energy (DB2 1322605). No toggle: it is the core.
    shifting_power = {
        id = 1322605,
        cast = 0,
        -- spec D5; checkpoint Q4. 8 s by hotfix 113554 (wowsims 5508974417; Improved Shifting Power removed; the
        -- DB2 70707 base file still says 16). The Howling Idol's equip aura (1291059) takes 0.5 s off (DB2 1291059
        -- effect 1310233 -500 ms; wowsims sim/druid/item_idols.go and TestHowlingIdolShortensShiftingPower, both pins).
        cooldown = function()
            return buff.howling_idol.up and 7.5 or 8
        end,
        gcd = "totem",

        spend = function()
            return 0.55
        end,
        spendType = "mana",

        startsCombat = false,
        known = knows(SHIFTING_POWER),
        form = "cat_form",

        now = function()
            gain(SHIFTING_POWER_ENERGY + (buff.wolfshead_helm.up and 5 or 0), "energy")
        end,

        handler = function()
            gain(SHIFTING_POWER_ENERGY + (buff.wolfshead_helm.up and 5 or 0), "energy")
        end,
    },

    shred = {
        id = 5221,
        copy = rest(SHRED),
        cast = 0,
        cooldown = 0,
        gcd = "totem",

        spend = function()
            return max(0, 60 - 6 * talent.improved_shred.rank)
        end, -- Shredding Attacks
        spendType = "energy",

        startsCombat = true,
        refundOnAvoid = true, -- wowsims shred.go; DB2 Discount Power On Miss
        known = knows(SHRED),
        form = "cat_form",

        -- Shred needs us behind the target: the packs' Shred and Claw lines choose by `target.is_targeting_player`,
        -- `settings.behind` and Shredding Attacks (tools/wowsims/specs/druid_feral.lua, L602)
        now = function()
            gain(1, "combo_points")
        end,

        handler = function()
            gain(1, "combo_points")
        end,
    },

    starfire = {
        id = 2912,
        expects = "instant",
        school = "arcane",
        copy = rest(STARFIRE),
        -- 3.5 s less Improved Starfire (0.1 a rank) and the Eclipse cut, then Nature's Grace's 10 % cast speed
        cast = function()
            local t = 3.5 - 0.1 * talent.improved_starfire.rank
            if buff.eclipse.up then
                t = t - (ECLIPSE_CUT[talent.eclipse.rank] or 0)
            end
            if buff.natures_grace.up then
                t = t / 1.1
            end
            return t
        end,
        cooldown = 0,
        gcd = "spell",

        spend = function()
            return byRank(STARFIRE_COST, STARFIRE) * moonglow(talent.moonglow.rank)
        end,
        spendType = "mana",

        startsCombat = true,
        known = knows(STARFIRE),
        nobuff = "feral_form",

        -- Every Starfire cast spends an Eclipse charge, a missed one too (wowsims talents_balance.go applyEclipse); the
        -- belief at the cast with `removeStack` (aura audit C4).
        now = function()
            if buff.eclipse.up then
                removeStack("eclipse")
            end
        end,

        handler = function()
            if buff.eclipse.up then
                removeStack("eclipse")
            end
        end,
    },

    swipe_bear = {
        id = 779,
        copy = rest(SWIPE),
        cast = 0,
        cooldown = 0,
        gcd = "spell",

        spend = function()
            return max(0, 20 - talent.ferocity.rank)
        end,
        spendType = "rage",

        startsCombat = true,
        known = knows(SWIPE),
        form = "bear_form",
        onCrit = primalFuryOnCrit(),
    },

    thorns = {
        id = 467,
        copy = rest(THORNS),
        cast = 0,
        cooldown = 0,
        gcd = "spell",

        spend = function()
            return byRank(THORNS_COST, THORNS) * moonglow(talent.moonglow.rank)
        end,
        spendType = "mana",

        startsCombat = false,
        known = knows(THORNS),
        nobuff = "feral_form",

        now = function()
            applyBuff("thorns")
        end,

        handler = function()
            applyBuff("thorns")
        end,
    },

    travel_form = {
        id = 783,
        cast = 0,
        cooldown = 0,
        gcd = "spell",

        spend = function()
            return 0.20
        end,
        spendType = "mana",

        startsCombat = false,
        known = knows(TRAVEL_FORM),
        nobuff = "travel_form",

        now = function()
            for i = 1, #FORMS do
                removeBuff(FORMS[i])
            end
            removeBuff("maul")
            applyBuff("travel_form")
        end,

        handler = function()
            swap_form("travel_form")
        end,
    },

    -- Swiftmend (consumes a Rejuvenation or Regrowth: no HoT aura in the pack, so only the press is modelled).
    swiftmend = {
        id = 18562,
        cast = 0,
        cooldown = 15,
        gcd = "spell",

        spend = 0.2,
        spendType = "mana",

        startsCombat = false,
        known = knows(SWIFTMEND),
        nobuff = "feral_form",
    },

    wild_growth = {
        id = 408120,
        copy = rest(WILD_GROWTH),
        cast = function()
            return 3 - 0.1 * talent.improved_healing_touch.rank -- Naturalist's mask holds Wild Growth
        end,
        cooldown = 6,
        gcd = "spell",

        spend = function()
            return byRank(WILD_GROWTH_COST, WILD_GROWTH)
        end,
        spendType = "mana",

        startsCombat = false,
        known = knows(WILD_GROWTH),
        nobuff = "feral_form",
    },

    tranquility = {
        id = 740,
        copy = rest(TRANQUILITY),
        cast = 10,
        channeled = true,
        cooldown = function()
            return 300 * (1 - 0.3 * talent.improved_tranquility.rank) -- Improved Tranquility 17123 effect 1: -30 / -60%
        end,
        gcd = "spell",

        spend = function()
            return byRank(TRANQUILITY_COST, TRANQUILITY) * (1 - 0.02 * talent.tranquil_spirit.rank)
        end,
        spendType = "mana",

        startsCombat = false,
        known = knows(TRANQUILITY),
        nobuff = "feral_form",
    },

    rebirth = {
        id = 20484,
        copy = rest(REBIRTH),
        cast = function()
            return buff.natures_swiftness.up and 0 or 2
        end,
        cooldown = 1800,
        gcd = "spell",

        spend = 0.85,
        spendType = "mana",

        startsCombat = false,
        known = knows(REBIRTH),
        nobuff = "feral_form",

        now = function()
            removeBuff("natures_swiftness")
        end,

        handler = function()
            removeBuff("natures_swiftness")
        end,
    },

    hibernate = {
        id = 2637,
        copy = rest(HIBERNATE),
        cast = function()
            return buff.natures_swiftness.up and 0 or 1.5
        end,
        cooldown = 0,
        gcd = "spell",

        spend = function()
            return byRank(HIBERNATE_COST, HIBERNATE)
        end,
        spendType = "mana",

        startsCombat = true,
        known = knows(HIBERNATE),
        nobuff = "feral_form",

        now = function()
            removeBuff("natures_swiftness")
        end,

        handler = function()
            removeBuff("natures_swiftness")
        end,
    },

    soothe_animal = {
        id = 2908,
        copy = rest(SOOTHE_ANIMAL),
        cast = function()
            return buff.natures_swiftness.up and 0 or 1.5
        end,
        cooldown = 0,
        gcd = "spell",

        spend = function()
            return byRank(SOOTHE_ANIMAL_COST, SOOTHE_ANIMAL)
        end,
        spendType = "mana",

        startsCombat = false,
        known = knows(SOOTHE_ANIMAL),
        nobuff = "feral_form",

        now = function()
            removeBuff("natures_swiftness")
        end,

        handler = function()
            removeBuff("natures_swiftness")
        end,
    },

    abolish_poison = {
        id = 2893,
        cast = 0,
        cooldown = 0,
        gcd = "spell",

        spend = 0.16,
        spendType = "mana",

        startsCombat = false,
        defensives = true,
        known = knows(ABOLISH_POISON),
        nobuff = "feral_form",
    },

    cure_poison = {
        id = 8946,
        cast = 0,
        cooldown = 0,
        gcd = "spell",

        spend = 0.16,
        spendType = "mana",

        startsCombat = false,
        defensives = true,
        known = knows(CURE_POISON),
        nobuff = "feral_form",
    },

    remove_curse = {
        id = 2782,
        cast = 0,
        cooldown = 0,
        gcd = "spell",

        spend = 0.1,
        spendType = "mana",

        startsCombat = false,
        defensives = true,
        known = knows(REMOVE_CURSE),
        nobuff = "feral_form",
    },

    revive = {
        id = 1237951,
        cast = 10,
        cooldown = 0,
        gcd = "off", -- the pin's row has no GCD

        spend = 0.75,
        spendType = "mana",

        startsCombat = false,
        known = knows(REVIVE),
        nobuff = "feral_form",
    },

    -- Cat Form's Feral Charge (the pin's 414924: 30 s, the spell GCD, no cost, Cat stance only); the Bear Form charge
    -- above spends 5 rage.
    feral_charge_cat = {
        id = 414924,
        cast = 0,
        cooldown = 30,
        gcd = "spell",

        startsCombat = true,
        known = knows(FERAL_CHARGE),
        form = "cat_form",
    },

    wrath = {
        id = 5176,
        expects = "travel",
        velocity = 20,
        school = "nature",
        copy = rest(WRATH),
        cast = function()
            if buff.natures_swiftness.up then
                return 0
            end
            local t = byRank(WRATH_CAST, WRATH) - 0.1 * talent.improved_wrath.rank
            if buff.natures_grace.up then
                t = t / 1.1
            end
            return t
        end,
        cooldown = 0,
        gcd = "spell",

        spend = function()
            return byRank(WRATH_COST, WRATH)
                * moonglow(talent.moonglow.rank)
                * (1 - 0.5 * talent.improved_wrath.rank / 5)
        end,
        spendType = "mana",

        startsCombat = true,
        known = knows(WRATH),
        nobuff = "feral_form",

        -- Nature's Swiftness spent (the handler's), and Eclipse's charges (R §9 open: +1 or +2 a Wrath) while the
        -- talent is known.
        now = function()
            removeBuff("natures_swiftness")
            if talent.eclipse.rank > 0 then
                addStack("eclipse", nil, 2)
            end
        end,

        handler = function()
            removeBuff("natures_swiftness")
            if talent.eclipse.rank > 0 then
                addStack("eclipse", nil, 2)
            end
        end,
    },
})

-- The setting the packs' Shred and Claw lines read (TDF's name and default): Shred as if always behind the target, the
-- target attacking us or not (L603); Guardian's is below (its imported cat lists).
local behind = {
    type = "toggle",
    name = L["Always Behind"],
    desc = L["Hekili assumes you are always behind the target. Below 2 ranks of Shredding Attacks, Claw is still preferred unless Clearcasting makes Shred free."],
    width = "full",
}
spec:RegisterSetting("behind", false, behind, "feral") -- (lane SET-D) not Balance: no Balance line reads it
-- (L1808) Barkskin outside Bear Form, 50% (the review's value; the owner: "barkskin is available in all forms", so no
-- line is gated on a form): Balance's own line reads barkskin_health (any form), Feral's own list barkskin_cat_health
-- (every form but Bear, where the imported Guardian line reads barkskin_health: one line a form, never two), each on
-- its own page before any imported section; on Guardian's page too under Cat Form (below: Guardian imports Feral's
-- lists). Feral's and Guardian's pages each show both, so each label names its form, as the sections do.
spec:RegisterSetting("barkskin_health", 50, spec:HealthOption("barkskin"), "balance")
spec:RegisterSetting("barkskin_cat_health", 50, spec:HealthOption("barkskin", "cat_form"), "feral")

-- The maintenance debuff (tools/wowsims/apl.lua rule 15; the recipe's `maintenance`): a raid's debuff, off in game
-- (open-world mobs die before it pays off); the harness turns it on for wowsims's raid boss (its own setup, tests/Forever/helpers/harness_settings.lua).
local roar = {
    type = "toggle",
    name = L["Maintain Demoralizing Roar"],
    spell = "demoralizing_roar",
    desc = L["Refresh Demoralizing Roar when it expires on your target. With Defensives enabled, also use it on engaged packs and single dungeon enemies you are tanking."],
    width = "full",
}
spec:RegisterSetting("maintain_demoralizing_roar", false, roar, "guardian")
-- (L1808, owner "Setting per line") the health thresholds of Guardian's defensive lines (its wowsims values), on
-- Guardian's page with its own settings (before the generated cards; Feral's page shows them under Bear Form, below)
local GUARDIAN_HEALTH = {
    { key = "barkskin_health", default = 60, ability = "barkskin", form = "bear_form" },
    { key = "frenzied_regeneration_health", default = 25, ability = "frenzied_regeneration" },
}
for _, s in ipairs(GUARDIAN_HEALTH) do
    spec:RegisterSetting(s.key, s.default, spec:HealthOption(s.ability, s.form), "guardian")
end

-- BEGIN generated settings: `make wowsims-settings` writes these lines from tools/wowsims/settings/druid.lua
-- (edit that file, not these lines; tests/Forever/settings_generated_spec.lua)
local SETTINGS_SECTIONS = {
    bear_form = {
        name = L["Bear Form (Guardian)"],
        desc = L["These settings come from the Guardian priority. They apply only while you are in Bear Form."],
    },
    bite_energy = { name = L["Ferocious Bite Energy"], desc = L["Energy pooled before a Ferocious Bite."] },
    bite_when = {
        name = L["Ferocious Bite Timing"],
        desc = L["The combo points and Rip time a Ferocious Bite needs."],
    },
    builders = {
        name = L["Builders and pooling"],
        desc = L["When a builder that costs energy is used or energy is pooled."],
    },
    cat_form = {
        name = L["Cat Form (Feral)"],
        desc = L["These settings come from the Feral priority. They apply only while you are in Cat Form."],
    },
    energy_cooldowns = { name = L["Energy cooldowns"], desc = L["The energy below which Shifting Power is used."] },
    rage = { name = L["Rage"], desc = L["Rage kept before a rage spender."] },
    rip = { name = L["Rip"], desc = L["When Rip is applied and refreshed."] },
    short_fights = {
        name = L["Short fights"],
        desc = L["The Claw and Ferocious Bite window for fights that end soon."],
    },
}
spec:RegisterSetting("rip_target_cp", 4, {
    type = "range",
    name = L["Rip Combo Points"],
    desc = L["The combo points Rip is applied with."],
    min = 1,
    max = 5,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.rip,
    spell = "rip",
    advanced = true,
    unit = L["combo points"],
}, "feral")
spec:RegisterSetting("rip_preferred_cp", 5, {
    type = "range",
    name = L["Rip Combo Points (Blood Frenzy 0 or 2)"],
    desc = L["The combo points Rip waits for when Blood Frenzy has 0 or 2 points."],
    min = 1,
    max = 5,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.rip,
    spell = "rip",
    advanced = true,
    unit = L["combo points"],
}, "feral")
spec:RegisterSetting("rip_min_fight_left", 8, {
    type = "range",
    name = L["Rip Minimum Time to Die"],
    desc = L["No new Rip once the target has less than this left to live; below it, the fight-end Ferocious Bite is used instead."],
    min = 1,
    max = 60,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.rip,
    spell = "rip",
    advanced = true,
    unit = L["seconds"],
}, "feral")
spec:RegisterSetting("bite_min_cp", 5, {
    type = "range",
    name = L["Ferocious Bite Minimum Combo Points"],
    desc = L["The combo points Ferocious Bite needs without Blood Frenzy."],
    min = 1,
    max = 5,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.bite_when,
    spell = "ferocious_bite",
    advanced = true,
    unit = L["combo points"],
}, "feral")
spec:RegisterSetting("bite_min_cp_blood_frenzy", 4, {
    type = "range",
    name = L["Ferocious Bite Combo Points (Frenzy)"],
    desc = L["The combo points Ferocious Bite needs with Blood Frenzy."],
    min = 1,
    max = 5,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.bite_when,
    spell = "ferocious_bite",
    advanced = true,
    unit = L["combo points"],
}, "feral")
spec:RegisterSetting("bite_min_rip_remains", 4, {
    type = "range",
    name = L["Ferocious Bite Minimum Rip Time"],
    desc = L["The time Rip must have left on the target before a Ferocious Bite, without Blood Frenzy."],
    min = 1,
    max = 20,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.bite_when,
    spell = "ferocious_bite",
    advanced = true,
    unit = L["seconds"],
}, "feral")
spec:RegisterSetting("bite_min_rip_remains_blood_frenzy", 3, {
    type = "range",
    name = L["Ferocious Bite Rip Time (Frenzy)"],
    desc = L["The time Rip must have left on the target before a Ferocious Bite, with Blood Frenzy."],
    min = 1,
    max = 20,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.bite_when,
    spell = "ferocious_bite",
    advanced = true,
    unit = L["seconds"],
}, "feral")
spec:RegisterSetting("bite_fight_end_cp", 5, {
    type = "range",
    name = L["Ferocious Bite Fight-End Combo Points"],
    desc = L["The combo points of the last Ferocious Bite before the target dies."],
    min = 1,
    max = 5,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.bite_when,
    spell = "ferocious_bite",
    advanced = true,
    unit = L["combo points"],
}, "feral")
spec:RegisterSetting("bite_energy", 75, {
    type = "range",
    name = L["Ferocious Bite Energy"],
    desc = L["The energy pooled before a Ferocious Bite."],
    min = 1,
    max = 100,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.bite_energy,
    spell = "ferocious_bite",
    advanced = true,
    unit = L["energy"],
}, "feral")
spec:RegisterSetting("bite_energy_reduced", 60, {
    type = "range",
    name = L["Ferocious Bite Reduced Energy"],
    desc = L["The lower energy pooled before a Ferocious Bite at 5 combo points."],
    min = 1,
    max = 100,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.bite_energy,
    spell = "ferocious_bite",
    advanced = true,
    unit = L["energy"],
}, "feral")
spec:RegisterSetting("bite_energy_clearcasting", 45, {
    type = "range",
    name = L["Ferocious Bite Clearcasting Energy"],
    desc = L["The energy pooled before a Ferocious Bite while Clearcasting is up."],
    min = 1,
    max = 100,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.bite_energy,
    spell = "ferocious_bite",
    advanced = true,
    unit = L["energy"],
}, "feral")
spec:RegisterSetting("builder_energy", 60, {
    type = "range",
    name = L["Builder Energy"],
    desc = L["The energy at which a builder that costs energy is used once combo points are pooled."],
    min = 1,
    max = 100,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.builders,
    advanced = true,
    unit = L["energy"],
}, "feral")
spec:RegisterSetting("builder_pool_cp", 4, {
    type = "range",
    name = L["Pooling Combo Points"],
    desc = L["Below these combo points a builder is used whatever your energy; from them on it waits for the builder energy."],
    min = 1,
    max = 5,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.builders,
    advanced = true,
    unit = L["combo points"],
}, "feral")
spec:RegisterSetting("builder_pool_cp_blood_frenzy", 3, {
    type = "range",
    name = L["Pooling Combo Points (Blood Frenzy)"],
    desc = L["The same with 2 points in Blood Frenzy."],
    min = 1,
    max = 5,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.builders,
    advanced = true,
    unit = L["combo points"],
}, "feral")
spec:RegisterSetting("short_fight_rip_remains", 2, {
    type = "range",
    name = L["Minimum Rip Time"],
    desc = L["In a short fight with Claw, the time Rip must have left on the target before a Ferocious Bite."],
    min = 1,
    max = 20,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.short_fights,
    spell = "rip",
    advanced = true,
    unit = L["seconds"],
}, "feral")
spec:RegisterSetting("short_fight_length", 60, {
    type = "range",
    name = L["Length Limit"],
    desc = L["A fight this long or shorter counts as a short fight."],
    min = 1,
    max = 300,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.short_fights,
    advanced = true,
    unit = L["seconds"],
}, "feral")
spec:RegisterSetting("shifting_power_energy", 53, {
    type = "range",
    name = L["Shifting Power Energy"],
    desc = L["Shifting Power is used at or below this energy."],
    min = 1,
    max = 100,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.energy_cooldowns,
    spell = "shifting_power",
    advanced = true,
    unit = L["energy"],
}, "feral")
spec:RegisterSetting("maul_min_rage", 20, {
    type = "range",
    name = L["Maul Minimum Rage"],
    desc = L["Maul is used only with at least this much rage."],
    min = 1,
    max = 100,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.rage,
    spell = "maul",
    advanced = true,
    unit = L["rage"],
}, "guardian")
spec:RegisterSetting("rip_target_cp", 4, {
    type = "range",
    name = L["Rip Combo Points"],
    desc = L["The combo points Rip is applied with."],
    min = 1,
    max = 5,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.cat_form,
    spell = "rip",
    advanced = true,
    unit = L["combo points"],
}, "guardian")
spec:RegisterSetting("rip_preferred_cp", 5, {
    type = "range",
    name = L["Rip Combo Points (Blood Frenzy 0 or 2)"],
    desc = L["The combo points Rip waits for when Blood Frenzy has 0 or 2 points."],
    min = 1,
    max = 5,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.cat_form,
    spell = "rip",
    advanced = true,
    unit = L["combo points"],
}, "guardian")
spec:RegisterSetting("rip_min_fight_left", 8, {
    type = "range",
    name = L["Rip Minimum Time to Die"],
    desc = L["No new Rip once the target has less than this left to live; below it, the fight-end Ferocious Bite is used instead."],
    min = 1,
    max = 60,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.cat_form,
    spell = "rip",
    advanced = true,
    unit = L["seconds"],
}, "guardian")
spec:RegisterSetting("bite_min_cp", 5, {
    type = "range",
    name = L["Ferocious Bite Minimum Combo Points"],
    desc = L["The combo points Ferocious Bite needs without Blood Frenzy."],
    min = 1,
    max = 5,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.cat_form,
    spell = "ferocious_bite",
    advanced = true,
    unit = L["combo points"],
}, "guardian")
spec:RegisterSetting("bite_min_cp_blood_frenzy", 4, {
    type = "range",
    name = L["Ferocious Bite Combo Points (Frenzy)"],
    desc = L["The combo points Ferocious Bite needs with Blood Frenzy."],
    min = 1,
    max = 5,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.cat_form,
    spell = "ferocious_bite",
    advanced = true,
    unit = L["combo points"],
}, "guardian")
spec:RegisterSetting("bite_min_rip_remains", 4, {
    type = "range",
    name = L["Ferocious Bite Minimum Rip Time"],
    desc = L["The time Rip must have left on the target before a Ferocious Bite, without Blood Frenzy."],
    min = 1,
    max = 20,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.cat_form,
    spell = "ferocious_bite",
    advanced = true,
    unit = L["seconds"],
}, "guardian")
spec:RegisterSetting("bite_min_rip_remains_blood_frenzy", 3, {
    type = "range",
    name = L["Ferocious Bite Rip Time (Frenzy)"],
    desc = L["The time Rip must have left on the target before a Ferocious Bite, with Blood Frenzy."],
    min = 1,
    max = 20,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.cat_form,
    spell = "ferocious_bite",
    advanced = true,
    unit = L["seconds"],
}, "guardian")
spec:RegisterSetting("bite_fight_end_cp", 5, {
    type = "range",
    name = L["Ferocious Bite Fight-End Combo Points"],
    desc = L["The combo points of the last Ferocious Bite before the target dies."],
    min = 1,
    max = 5,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.cat_form,
    spell = "ferocious_bite",
    advanced = true,
    unit = L["combo points"],
}, "guardian")
spec:RegisterSetting("bite_energy", 75, {
    type = "range",
    name = L["Ferocious Bite Energy"],
    desc = L["The energy pooled before a Ferocious Bite."],
    min = 1,
    max = 100,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.cat_form,
    spell = "ferocious_bite",
    advanced = true,
    unit = L["energy"],
}, "guardian")
spec:RegisterSetting("bite_energy_reduced", 60, {
    type = "range",
    name = L["Ferocious Bite Reduced Energy"],
    desc = L["The lower energy pooled before a Ferocious Bite at 5 combo points."],
    min = 1,
    max = 100,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.cat_form,
    spell = "ferocious_bite",
    advanced = true,
    unit = L["energy"],
}, "guardian")
spec:RegisterSetting("bite_energy_clearcasting", 45, {
    type = "range",
    name = L["Ferocious Bite Clearcasting Energy"],
    desc = L["The energy pooled before a Ferocious Bite while Clearcasting is up."],
    min = 1,
    max = 100,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.cat_form,
    spell = "ferocious_bite",
    advanced = true,
    unit = L["energy"],
}, "guardian")
spec:RegisterSetting("builder_energy", 60, {
    type = "range",
    name = L["Builder Energy"],
    desc = L["The energy at which a builder that costs energy is used once combo points are pooled."],
    min = 1,
    max = 100,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.cat_form,
    advanced = true,
    unit = L["energy"],
}, "guardian")
spec:RegisterSetting("builder_pool_cp", 4, {
    type = "range",
    name = L["Pooling Combo Points"],
    desc = L["Below these combo points a builder is used whatever your energy; from them on it waits for the builder energy."],
    min = 1,
    max = 5,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.cat_form,
    advanced = true,
    unit = L["combo points"],
}, "guardian")
spec:RegisterSetting("builder_pool_cp_blood_frenzy", 3, {
    type = "range",
    name = L["Pooling Combo Points (Blood Frenzy)"],
    desc = L["The same with 2 points in Blood Frenzy."],
    min = 1,
    max = 5,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.cat_form,
    advanced = true,
    unit = L["combo points"],
}, "guardian")
spec:RegisterSetting("short_fight_rip_remains", 2, {
    type = "range",
    name = L["Short Fight Rip Time"],
    desc = L["In a short fight with Claw, the time Rip must have left on the target before a Ferocious Bite."],
    min = 1,
    max = 20,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.cat_form,
    spell = "rip",
    advanced = true,
    unit = L["seconds"],
}, "guardian")
spec:RegisterSetting("short_fight_length", 60, {
    type = "range",
    name = L["Short Fight Length"],
    desc = L["A fight this long or shorter counts as a short fight."],
    min = 1,
    max = 300,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.cat_form,
    advanced = true,
    unit = L["seconds"],
}, "guardian")
spec:RegisterSetting("shifting_power_energy", 53, {
    type = "range",
    name = L["Shifting Power Energy"],
    desc = L["Shifting Power is used at or below this energy."],
    min = 1,
    max = 100,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.cat_form,
    spell = "shifting_power",
    advanced = true,
    unit = L["energy"],
}, "guardian")
spec:RegisterSetting("maul_min_rage", 20, {
    type = "range",
    name = L["Maul Minimum Rage"],
    desc = L["Maul is used only with at least this much rage."],
    min = 1,
    max = 100,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.bear_form,
    spell = "maul",
    advanced = true,
    unit = L["rage"],
}, "feral")
-- END generated settings

-- The settings the imported lists read (APLs/packs.lua: Guardian's lists in Feral's pack for Bear Form, Feral's in
-- Guardian's for Cat Form), on the importing spec's page too, below its own under a section. Each spec keeps its own
-- value: `settings.x` reads the active spec's (sharing the other spec's would need a cross-spec read in the core).
-- (SET-D review M3) the generated block's import cards, so these join the generated settings' card of the same import
local function imported(option, section)
    local o = { section = section }
    for k, v in pairs(option) do
        o[k] = v
    end
    return o
end
spec:RegisterSetting("maintain_demoralizing_roar", false, imported(roar, SETTINGS_SECTIONS.bear_form), "feral")
-- (L1808, owner "Setting per line") the health thresholds of Guardian's defensive lines (its wowsims values), on Feral's
-- page too under Bear Form: Feral imports those lines
for _, s in ipairs(GUARDIAN_HEALTH) do
    spec:RegisterSetting(
        s.key,
        s.default,
        imported(spec:HealthOption(s.ability, s.form), SETTINGS_SECTIONS.bear_form),
        "feral"
    )
end
spec:RegisterSetting("behind", false, imported(behind, SETTINGS_SECTIONS.cat_form), "guardian")
spec:RegisterSetting(
    "barkskin_cat_health",
    50,
    imported(spec:HealthOption("barkskin", "cat_form"), SETTINGS_SECTIONS.cat_form),
    "guardian"
)

-- The priorities, written by `make packs` (tools/make_pack.lua) from APLs/packs.lua and APLs/*.simc (a wowsims.com
-- pack's from its recipe, `make wowsims-packs`); edit those and run it, never these blocks
-- (tests/Forever/druid_spec.lua checks they match). Your talents pick one (the selector); /hekili priority <name> keeps another. Restoration is deferred.
spec:RegisterPack(
    "Feral (wowsims.com)",
    20261130004,
    [[Hekili:S31wVTosY5Fl6ffjCorhjFBMDG1bibdsWeKmiiEYRIhAkklUMsKHKYoAGG)TVvFHK99luuY27Q9HDoMxQ6RRU6QQU6ILwmBXFS4HLHvXl(9RME1DZMD90PtVzXdv7ZJx8qEy0ZHpb)JTHBG)))T4IW03(XOxZETmzt5KOSnJrp0(0SWLic94UK0QFB7IhvsZY84Ofp8R)p)V)2V(lRqKAXdRtwUmM88XLrQ5WV82pQwh)2pOx7BRYkIFjU4TFSmEv4U0Q3(X)Y)9)5B)aU8B)O(93L8ne3k)2YIDjl)gMBrHvFlmpT8BHldZRsEjEc8xt(RLzBh)vGffHBltbqVe(3ziwMu(2pcxUmB7)e8pEoEF5K3(XVgwf(lkGYO)RF7paISUQkV8x(23EkPA9UhrO)Bcp6yGMaIdFC6QPtJVzv0pFnq2FBtEwrfWM)9DHfltc3kicGxOKkfEmoe4xAszvjWW4TvXfii)66Ku0D3TA1e0Jea8BZKD5tG5NISvWnx8qyuvs22Y5rHPPbK)iarOVIMDNJERVMSAUejE7)G(IFz(3EjSij8X0yYR8sWMKLRsEADvWJjvXbjLbVcJJ1yW818DfXZN91xct3fpF0OrdiKzcmpqi9ZBZED7bm)AU2U8XdRctHX1KCyGfwLvSpyzszusEAY24jXBrSF5WrJAEQKnHPbR2vSV5MGi7XSG8SKTvG8Bxrb8GFFEzCvvY2NkNGX6MKTbr5bpMMLTmyf8e)5(XhgnOxO64XMXxJOOijNkfwgJLdOlueVjmzBPksd3oGEBEKBb6iPp92jBa9HxIxguUgKVnpXaJVVLx2Ljm6ZuUozfAqbYXxJlAUlEWNSmlniBvaSAnlkPApwzyuvYM4VquYOd9X33kAkxdkCbKBdm4PQ1J9w8YsdgjmwOErU5NA5y8)du4ilRtb7irHLONhq1W4TXfpTFsAMivi3iG95rsFLezKfQCy0i1lvV9GQfLGD)N)(8RSmxbJjBGhE6DrONe(FMSzMhMSma5PCzmyJnPQmamSxtK8SSublNdUy78ITZpQ2aUy7SBYnd2oh8p6gphQJtZNDqjDO2sBgbguRmokuA4P(MgvMg)oQUccmvtz3ljFq(wqwynpt(5ui4NiqWbaN76W)VDHvjryxQO9dHxpewnF6q8EjXxpa4cqFyaBC3snx)iPtTh(JKm4HBcmRue)eATsi6gFfMdYtd3h8yCA2RTlQu(WbRJdtRwJXXObK)GATR(VkIHTxdZvqOizp9uA8eyx6XBlHTBxoeVn8aYfIhwe(umEH8SPK5vLSCYsG69Xi72BXWwhQ4gMGgAzjee2XIlImPSkBB8x3vgdkTRcEkAjeBNgPoZl0NYAxWjzXgwW5muBFNZjAFmS45YNt0Q6wF)a06MEexeTHAQ7ScasivLTlATaEVzQgfYreUI8AdMSqK4a5kGAzEybrZySnwxe)x39cy30)LcmmMmKzjLtd7OWTrXPbON5RO)VGMmmrSJXdNFYmC2Tf7mGGN6fR4aAcQclEk2QDp1OPXO65fmM0iSWB2P)oXBW(vr2RvNF2Qvt0hwtIkgtFKo4b1qPBkSqe4q8kbqCdLXyeHFAewJttrghi3cfbnHTLXPRci33gTdFmlnPCnk2KsqaOK6K7Hip(w8VcEe4pFbeh7itB29IaJzYYGcin2FmTbmEIcDdLXJxHqYWaJFUgJpkLXp(MKYs0wASq6kyxzBl1sq87sEgh1iORvAeD1xHD6OMhXPWEzAUge3CXEBmGp4qHhLJfyYr)RxdH4BdqpOn6Zf0i(jBsued1j0dUJnYrDnSgTmtiaHwroko0IID5v1AgirFaS5HNCWPE5ALuAWJzLLODwGwFpjbg8O)2B6dipfTzDKTIImYrDO3dOWdpKUxEXR7KMesRjvRid2icChYORMn43WjAVkmUijoyvsrmdnzUAqEs0ZO9hztBpcS)vaRlHOHQuawYUo((0ghaSpVnQhVffRVwrqfS5YGSCuO1uYtEbBKvCWltUd1Mc2LwhdfiB3LJsvWM9OSLIvQY2vvMSm(2XYQv0DaqeRei0ATmhppXyKmNzIJoxYasNMrd3vLfewvfg9ScbMXXZbPX)yfW3ga2KLTTrKwpsBFy8ODO68rpugECGrw6sfs18KyzAe4lgwHDOwNZAOUVcBjB9jaVJgqrc9TX8zck84augcNpvXqYgwXzeH1l1UgVDyThGDmjtm8f0MKjAy8xd83st6c5LFmEDY2L(JNv4KOKTReFeUQb2Y9iujp7PjvH3Cq91VQE9gyZaK0vlNF9DtTp7wKKlcRbccmzOrfkPXW22Bpt6Hm5KLOQPlzNQV(1u6Mg)smokEGqAE0BQLD7kqZtQh6SPfTE6fGwuwPvBQMN3SlGmJACQzxbo7EeSdPaL8C3jaxe(ChGPL5rGMKjsfcs09CgyzqePfu3WCoNkZr5hO2b9rWMMSwGOnBIigkKhI6)opQ6EJj1OJ5JqDcP0HkEuiNFQHJetJIlyqBYMChgs5EYFKifarT2nJpBcku4mNEOn3J8cmszibdyIjaFSsenkIZ9a0z)GnqBfMel(eeAj0dmBgPJriCsU1QK40L1l)wgUbOpnMOdSUtWNfdjgz0(J3a2ieJz6a9VFnPcEJBToy42wc5rzoa7Azu5UYkq6gtYVnftm7vPVrLcRPEDO7yMHIjiaIEBzs89ZNPXc7vMNGyNFo0t(x7FXvC6UTXLbPOJavXcyQCJ9PQd4IB8j7jGD7T9nOvmhxxAgtmwjB)DWeg)XP5R(DJxpUdbNLI0ZEDiLIcNEhYG8ErzfZKVUW2pSjCBiRZwb6IC7(fPxf7mU)fHhNjcxkagI(x82Lbr5mNbU(dl9aZeZT3Q0oudhq1zaQEdQlBHvv)9GHiYUPwLfTRSEhYUpNqUcFbsGfkJANxWUbpWK9jY)cRdMgUhVlr1h6n9iZpOKl6dg4JGpA0oUiY0R8vMQrtHtnKGgSsUXsaYyDkyUsegRrZKdhWslqqcZvauomyK8QNVpFKH1pFzgtPQPPIhAeCKlZTrEQAsTTrfpyBX68Lzth)9ghRKNH16xZUgzRMnBykkn8vEiHVIiIyEmDac)iAWdo(wM9DJcYZKy9(53nTwHfmDeG5SkBBcZMcg30UetPBiPny(oNyGtXIA02C76Q6bSB4gMbvmBC3XjXpvJy9BSVElgszHWD5IQz45thkQ9QuC17dxIVqHXB0EW1tqiORnNppAVZd)z3n0Svk5mT0A1B4P3bDVp7Gmr(jAYrw83yJFOfhmhu5kBGWm2q9tyh0pDD)vuP8jF6Qnn9EyM8i0Oz2jQ1VpGlXOwVEIpWF3NOSeHKjLFVMOo4bMuhb4jEDZ4HkR18ddClZiQoaJgrLEfOlkd2W0fLHURmKSfGXlHDjhnzPOdrzsdfi7fIYp8Ol5pbPiAlm0utD)SBMoDi(pYJGTEKDpkrmpfTK58byZF21tvl8hY91M895ZUvmhmm5l7mKSug)FTm(Gc788h)ST9wkEQ1ECq14142buTWH64XF(yUamWVk(TiNFSewylGaJScF15IFTb6RUF(x8lcfqMhVxeZjW4XR5sn27(xpWXwk2E8Xd0PrcPeP71pwajCO)Wy97Rd4iLLkXvsV91a03OZ5Q)V)WGIdAxRqtFL(31c9xIvwRS)Uxy)kmw4FL835AN3rU3ya70YCtZOM5L1kMxXuQHkZVpzJLkX3jwDmfIVciXx594xZTcVxIwYvAVe16sH2lRwYxz9gysVvy9syqvL0ZpxPRq6LivBLZRIayqYu4861DRffEwO8MdSriakhkmEJb8Wh1VQcHxoCbITtnv(o5Ugk8DfoWiv6U4B6yHUlp8uuz79sHTlXjnvYoH0MlKDzPkFTxrOHCHRRqBZCLQBSq1LOMUktN8Y6kmDBdMpffIUS1tJB8Xe(DRWZLnHXuP59BHBll9CRqZLGytLL3V4RlfwUzZK8MeL32zn94QRojsUeCgdpwYFYAlPntZOCtGE9aPNREJ412BWxC8qvxTEQqIg(SznawQQsuZLqRPnLECBOS22QspecRTB0nOZvIjUrw3Dqos0fxgxa)3w)fINvetgIglRjZw(XQeDAQ2yQ0rEdqsI8r(MckoDMyzeRF7XoneyEDTfiS2y(1vBYUXwPnc7aNnxsLu7eQQOsdAbENvqN9pwx4hPHrOvg1LjTqEpB8pX)yhOR1Ux8U8jkU(Ja7OheIENPS1)Q8MGRJob2oy2LTon6U5xu5vnsR5wMHwZydDd0iJ4r0)HM8yREYLDir4fX9esvwV)6gvJgWIuX2e()3EeKOEu6b6)g2Hryqz4Q4XseOenPn)wQKADC6s8Bw7IIwmo1NKj(dEsKe7Yvywng2DAHIaMygJpc7Gv1EXnhilDcjozl4QocUjQ2b6mvaVzWEmvtJnH7eJQxAYIq)a0Jk9(0YZRUSyBIjT5Q1MQg1eefwOrVmnwfYLAIubl5IYaf(ivFnXh0Tw0xn26iZzcNvMDh6rKF6wJWSBwx0V1dd5AMQM5mFlugnZ2nku(AsEmEmZ8g4RHxKRq8osNlgXR2EWtmBAsqb9GIBO49qRb4Fb8vQFsYgWWxcujAcRK(OTdrU6Le)4e3FoPDO1vK3Q)oO9ldjZwmg1mOzCDTlL0U7cX1dO2PGrATE0C6SS3Q(8sNnbTswVLhkI(NLe3FxL5kALRo0q5XtUbEyfMMM9kwd5dHWVJQ3khPdLhM(L2a(mfBzBX8KgLYq6Xt21djTLeIBxUtuOlhCkhbC5GhDA3QKjA2nJ0Hd1QZ7417X0j)Wu5qK(9n(oESQsiu7UmFFpGv(LmFapQvLcYt9HUYX0Z2XVky85D7GyDahNJJK15zEpoktp5654yADvxZdM2FhyRa46PJULJQNLdXLxL(9(4C5qtFDWUCe9yoIx1Ras6Jd7vFaAchGH3h7R2a3We2JdaMpyhID8(5OGfC12Jhkm)G)8C8WC8S3oOyEPFxoYybT3E7WJ5OBFCmYMgQFcpqzEB6N1JwM3C6h8dzMdSFypUz9gQ5nk3PdEMJ4F0ocANwNZFIvTeO5Dn8BUvldu43Jv1MBbvp1K6NODETxOiRJ3EHGUKTb3ZGYrVzvpsHs)ogp7nZEoe2xzy5yL)(H4(lJlNpC7CgyqR06re6BRLtPW(C307NWhQ37u7VxWaO)zTrlWSMVKJfxgZIZ5aw2ZQJBTk(JdfVhTjFx1D9behtAF8bS8zbQ3AD(8b88E0e95xY8rRD6ZHUtvJ1NJj9zl2x9kUgbRNPvYDwXhKRWl5qAMCNtCb)IFhJPDYDctDtDAAf)cHFCcBk)8cR3N2ZphgoznQF(zV(OL9lS65K18(54ZPOn(Bu08PiTxUp8EFBT)8Ul(K1K)5a)NM29phQ)q14)f9N8r(NaaEBDx(Xa4iMlTlQmJ)((Nfa(P2pK)abidXt8pvaCmmxtijdy8oHDGr9dyVtX4oVxIc(tHFQJLxlEac(Oey3IF)QPxD3SzxpD60Bw8akT4Ll(JfpGEC4)(7Zq)bTnmT4FDXdeqc)xMKFV4HOcqvRije(xyKRkbZlQaEPHAnGZDsDTgsv7UXDkDJaL42S)IhmLb7w2Q8PyXGq2a7q6a9ir3OH1Tghw)(T36b471CCJa3DML5Y5QUxfLlEGzjfshVrsWWyem)j7Wuk70NrK2YBey)zZGvOqbzw8rVrVcCfjVgHX)IzLYBMkpaX5H0SYOI8wRkX1iamBQ7llytiNlRgSN0AmcenPkGGF6wx4L1e(YArSjpZWK9oAIMzn6IqLOP53lu1y)gbkrJ8kavhuxKvnuJvecm7CGdb1PlR)yUft4)0rORMBkj1ELLAmsfTN3cR2etZclmPCl)0y6lAiUjmeUu4AKdDjZ0yElAxTrdUnz0oYyZ5K2NKsJbMOX0AGjMhAw0Xp7RlD04y1eTuwtEs2LTru8GHjr0ysQlAsvlDOABELcAmt8kitHyJDi5ZyE4t0NywymTZysIT0i6TxugBiJYmHZr8gHZnnlkrCr0KsBqaLRnXoht2mMh6mgiMAyxSt5vAMXC)NCroAorYTqgFnrzOodcmzLuMJYjxgtR)Iz0AmRXSRF4VohEVEQlseDzoULj1)npX1TKwJWqr6K5YN8joHYoNrz8y7kZcoZ4(GB5lMXxwBQPffY6m3uNoxwuDe5JThsLCBUKXaxm8PAGJtR7je1nPr2N8iJrSwdKQ8EW7Pqorl18GRWlXSrNnsPYHKtHZLsWS3Qbtmo1f4L1ugWU)XZBRbcJ7F28sxbtkNU(betY5gp2jx0xRlSov7txLu(m0fHK(iQ5u6IXR9VXIBh7qNjzm1OxQh(WVbW6u3WlrVzwFGePe9ydmmzNrapw8Rqnz5sJgIv9YEJIrCAJX3odVer71w8csHB3Adr9DFiYWquv4l3OZbLUWxOW8813IKgqiuRZj1jZ7XzOlgj1gJGjbulvaDQbOXSopM1AmY(LjEIDSXTyP5g5r3nIkcDP9VOQ9gjmSDA7m4rkUfhXgWcUN4iQWBXXiDYJVJh54gnUXYMzQPntFqYrkFRyUiK29sBRrIr(Pn554NdrxD7EHP)COWY8jUTkDqNTcVxdDWToRu)2ALWcwDjHPNwTYKffxwNXVM6wDBNsp44ow5fpWE8Zifler90tIZ0vNT(2UyKcY22WMoOywtBhBQBTSj)7ztQBAthBxBclU8XnHwNYDyHMdRZemTFR4ERya2r09MoQ230NG(30rl6T7vqmbFmtmDDvGsHWqzjGx40I)w(t1XwotCiruv00G0uHklUuHixQqescvUuHi6G5Lke5sfImuI)xQqKUIQlviYLke5sfICPcrUuHixQqKWlviYLke5sfICPcr8g1xQqK(ScrSUeGEaUMTvuHgDRc3LQmXsADjZUerShFr(KMy2pd2MQgrB9VX64)f9Dm(ZT(IhYHq8WJ4xct3b)T(FRZv8JDo93hEiCLLHvzf7rHUfLKd7sjU5N((rJAEkCEfxTRyFZnv)Lc2w7hiaJYzCuEWJGdnq7cLZL9O88oOxilobVgOu7htBsETCG5t(S5NADzAd3oGEBESBd8Oza1)W7x)edm((wEzxMZOpdENUKmW8ACrZDXJ(KLzPOiWxH)AnR2J1hgHm88fUFf6hZufkLqSYvKJilafzt16X(lGzjcJmMiwVi58u1Cm()b6CKf3PGbgKhe45r22JB)8t5Pc5gbSppw(RKkJSqg4f1(vtFq1ItWv2ZOpdCZZxJhBf)WtVlc9K0t9vxqiQTRMhMSm4XDW2pJrh8lSrh02rPKopllvH11bxSVEX(6hARexSV2vjNb7RdUyGfnhOMtZND4GscrnT2oimOCzEGO0gu9nnQtn(DuRfKzQM2UxscHC2Gm2Az28ZPuWpzGGVas5MQl16AoHFp7YWiw41EQ7a91MWrfzJTdK3YPa3xfiWXFMREuHa6gRMpez)QAGtFZtgHyZhPSTsj4Of6kHLR1xGLtJ2Hcm4Da)jCvDGLJZ(bf9pz2tDqrPhC0djf1EGoLhBh7TtfKGB9AzvvKGwyz5GVDPkf65UVmgwoCA4oaaRvjGADYwR6UupdoC25VFqLRihmxluUvKdU1UIDEauP4i39SYhobiYIVjxkhc3q1rvpeAHVUJRxxnsCST5zCUW1Di(6lCItxxFgdiDNxOMQPO7nbAFkNcTOv3zjyQelgXRrPRgl0YtD5ztUUluYjmrT0JOX8rxG)kxnt119QAm0Yz)2pGanCOen0YyV2OaMeE3qPX8XTtnZqXCy2Tc1pUYc8qxXjiwGhsyWXk8q7ywN5ntv9XPR)tJtyTLcFGkc8VTt3o4uvFiDSKiCR)uJzGT6sWyvJyEazUssS9Xct4NpTP6woRU8s887UsvdT(dz9LODU9wlI4EPOtmptyOqu0zavvHOCm9o6ETsu0kR1vvPsvNsFpu6u5PODyOZKpojKQIxW5(IDp2ySXivNpIvCD1yZq27(K9X3OSry)gDrsxKKRdWhDVv2AFZ2NgN9zSZzJfyADd60KTDzN5Htp1iTXJeD7ca1UP7o(Tm331(QngX62dHgeFu9vBLFyZAB9gkt5hBc)CRDcPiTIEK2VBS5LvfG8V91y2nlBUG5DZs6gghn8KYCCxqit2EfaP2MhLUqZQx55D3vrDOwdyI1cFk2eDzPpfzTkb68Bs82XJDBb7HbGHVgAUE6Et3liCdWiAyOTFl)iNQJ7spvr3av7wZuTTxcnyQ0gP(se(g1WLzZW9gGLAiio46WVkhcdduKwbqOUltIVF(mn(tUY88kxR6)qFfdsFklT0ESQxvQQFuXp4KDUXMXL(bWT7guFlRsB3hXG2rDnQnXyb)(jFMwNtF(AkOZRAAclGR0GyjnTyugsjPqTmGC6SxsqYOvPBxwhoSjCBix3cHNYSDmK23TUhJ1BYxT5IOFSk5sDds0CJ3UmikNPKH0xxjmfp09ZV9wL2(AybQ0SqLOvDPETQ6ZUXpTTxhPTg7Zmf5k81zgws1(bAq8IdbP0MpvY)cR1MgUhNga1LneTOJQ5SaF0hOZ7yug191estns7xdSWwL9rMRr7It3LGu8sdJ1AP5kbZCTEnwN6mhsGLKGCgMmbWakbJKx19DMFY9Lx39LzmLgSMQkRr4rUmFgBOAs1MCv9KTfg5xMnDmGhUhI1MAZw95kFyBWkkn8vbuHVKiOyFoDyc)mAGeocFMmMGIy1KS9(53nTrRgm7eG5TklJctQcMg1UsuTloPn6)UNuNEF1V6gFv72QEU7ohhnGnViWuSIzR7oYzKtK8q)2mvNlM6TzjLcjpexQ0kMpDOOsVsPyFjeu1U7e3j6hUr)S7gA28MCYXATxo8C4)VVMEedfApWOGqWEb1pTIPV703Oo)4m9jpb148yOfFxW0LkhLdeMvhQFofj71nLE)v05Ht9mkA864eQUC0FCXhFeRGy2OU1VGS)XoKB00NUmHq1ayN98y6ZsaEMwG510h(JwXzuPji2t9IZXdv(XjbQzULtjvhDwJ8sVMvpPKWTVS7021AUOUCrDrwDrx(Us2cq8fXUTRptonTQ2gsr2viftyrqYFcYA0E5Oj)7(z3mD6q8FKhbBbl7Eu6Se(HiGjzxxpv9u0qUVZXVpF2TszYIjNKNSmDJeWEKDQwi10Gpy9XWxqgw3cUyHC4qTBCN2ANuY4HzSwlsPUd9ab2QQs8BHFbsrtiJd2IWXCmuM6sUgBqUT4XueA26JjmnH3k9D0KE8t0tNRHMN7iPVoBjrQocs)jV5V2J3XprV)w7D)Rdccdega)zXnD1hcJ7UtCqhA0eneM9z3MwcGkF81k96vmUzIjL)eOhT9(DvaIEeVifirVakJUflrpsv1D08Sq7tFZlc9iajlCGEK61Rwa9ifXxTa6fvv8n3Q36JL0WjoQ7PAxyPMWup(npc(5JBHFb0eMWX(hbZcqViKmg9lfzaOhCHleeOhS6cRfqpitXYeOhktXKeOhAsttnqpyAhloqV4gnWBTXCa6f1WeCnr38kefqpw()6Bhra6HghT4a9qDVPhqVTKTRU2BbPgOhKQyYa6XGhkgqpwYE6pEPeOhmzm)vb6Xmqo9fJ0a9qDGUmb6HMG0fgqpux(LhqpOPJGmB5)Psa9Gmi)d0dCdBEAm537YhqpOnZIfOhCNqjBa9yfrGvdIu6IM2gGkGLiB6Ox3h5tYOBd5P7WFY9D2dp6Uf1Xgt1oKSQd7pFXC18446D3QTVCwVX93vpp]]
)
spec:RegisterPack(
    "Balance (wowsims.com)",
    20261130000,
    [[Hekili:DB13VTTnq4)wYlEsybsYjETzbXbyfbdnfBbfvPVszkPtwSMMuLKkUziq)TVJs(h0YwRjzOV08qm9X7((U78DFsKXK7jX5udqU7SOZEZ4XNhH)rInpwbK4kA2c6C8GGUe))7OCQidAM5TsUsZwQdYKl9TU9ixsZTqLwZ4MBfK0JIQUcYiX38PpF7nxM2bgjUKLNdDra6SHy5YMzMs04ABHfsf8aOAMLdf0AUPz2F8X)QzgAUz2oeQzHwo1H5QAwE4AodPvC0uxGb4xc(Iwk8pfPqrfAoM454zPLsMUzgnpxk(f8Wc4rDqZSBOg6Lhjv8(7BVhbP0yQ0xggoNzkRtTzFypx9rmXmMMgvefbtkYU48aSnQKfmo2rOzgMuOdQuagCk1mL(1AQHLLGXV8uwX01MJg1wxTMtycdimnF4GO)1PHlLsXcMyB8NKwxue4AnOUAK3jDWvk55mX8eSB8aWF6ao8pojRuutPfD7LpajGawYa9vt26(RPo(bM9i0Pu1cnIIf2sGYnLbleYvIrR)svM5QPAWyqe1bB8oP7wxG6SOnsbCATgsKffjZZYNo(5HSt4daUTKQKwlVw83HWrOa41cqNWzZln7tGRxRa6c0nDcvq5p(pGAyxzcbOEaxLSjONNxHf5efSKYe6KUuDpBxF(fr(JwIiBZ9eU8Q3g5)KNRHjr9djY3V)KsbtbNwiZQ1tpRDAjh2oVyVdNv2pp1aIUEffhUosyU33l0YALILrfWHd9xpDIRNAdv5KxJ76jNyOCCGmaY4SkneacAkhYFQL3ngRR8h55DCphTNNijzlUES)tN0rCWgwdGVbz12bH97wTlSnFGeJssA0wp1AotB0TpFOtPepEx7ZlwZo5DBKQWpDwSjXzkMbumkEAWfCIbPBa0CxTDr7fT4FKnFlNNpaNB2TD577Vx1trWsWKEe4SHy7FBj0zL)LX5HAfwA)TxaT7ucE5mFGkIL838mj3vLXg3BFMXDGUJn4lg4xYTkpUf3Rxb6zibzZMFVx24m1EOa0(J6wJK4wPb7obc24OVlA90LCl)Dx0d1H2E3kK5s0bcATq0FL1TdpKE2)BbT)tfTDLXMB3w1JBt5H24BL)i25W4TVgZp3ACDv8G)gF1K2Ub2pO1MsPIe)EybJZW3S9px)IRTxt(3)]]
)
spec:RegisterPack(
    "Guardian (wowsims.com)",
    20261130004,
    [[Hekili:S31EVnosY9pl6FuKWmRh5zSNDVf2dqUS4c2GClcoV5FfhAYww8gArf(W(8cH5ZE6xKSFv9dsk)aRsaUDmFu9VUQQRQ6QlwA95R)913KgxJw)BFC1h)85N)PvRwDX6BQFApA9n7Jt(w8D4)XU47X)V)NnXLPzX7((xx8yXJvz3xDwsX9ljp3t5fXPeADBtwE9VUB9TgjB1EuY6B(L)X)7V(l)8DCQT(MTzPPi2RGQsahNF(7FTEl67FLFTpSPOe9aQ87FnfTjUjV(7F9F))5)(7FfF5V)vbs0K9bYWw9H0YMS0pSbvgNFlkU8dX7ZR(qCA8(6ShqNH)RZ(Nvf7w(E8WugVRkhd)u8)UGmSzvF)RXPPf7(3W)JVHEQ6SV)1FjUo(NnaNf)9F93XezBD9(QF(dF4US6Tn3sMbFq5rxIPjg1X3UAZQvOl2K8tFIqw0g0UkmKWJuXgmCX)3)AC53Q(wgE6eVdJPsSq5h20SlLaW)wjA3FKr(x)d0DOD4PxDwXogPX8RmmIsk2Tj7UMsYdTffNxVLCRsu12I8uYu5)ipUQklb)Kewg(YpsF3km3oPHaKh3IW34PIMYEkq4jn7kryw4T5imv(173xuwJV6FJWJvKEyavXfGjeOLNvvxHztOD1ikWECBwo(M32SzZz4NicZKU)SM9NHvVkl2GV36BItitTQRtIZZJy)reHoVNOFIVA97Z2CTkb(()f)1E31Fi()RbZDsO3I8SlWi7246RxnNQCqVEuggr7QxoFMnkr0GMaY0E5XrLnCvGOsbnG3NMvTpp(POBr5fpEDfQUoB3DvNz8HJycvkmwmJ9hN9TDfpU7q7F1kOxoVU4U7Wc80of150fvrSlGMtupplV4lxF(Q5uyBCiplft9jyID5LuudbkPz5ESoFfEDWiHfJJuvxSd9(MkueEzA0DjPxFoepx4fMsoThWep8r7lOSnVrA)78mc2B5M4Gaw79NsiXudAPSVsEc7PUOjzRcuVyfGI4c2GMexHn1rX)b2vWQJ7JlzQelDmYLO)zZdODdyfGW4YMWIKYNjn2PqckpI8iVN8)ern32Bbugn)OD00SRAB2MAgCAxIwvtzQXL3HCzRZmy6SJ(SIfBAdogArr)qgASjRYIhRF2hvqLWqg5fmZVe6tu)oygjdsxTeDFXdOOKMYkefq0hMavuEoXOa7w43IdSku(Mi29Dq64BlWbBSfBAmdhNOzIZUhH60Bj)ku8h8WIXlYZXCXm2RPoUmZJqiAzWq6ESftSRKiC0CrpMLNsXLSCMcpoHPp(9z4im3DNdkxVTOCxfi9OVk7z8tzGViPJV1Efrrr7qGYZQrDxldJ6NC5ZskiqMZK2ljpcuQX)RhJ3vxfrEqxsEXGdLFqbIZih(oUILI5mylz1LsSa9SBs4MLLn7RB1jiS9i82HUZT)7QTgj0SBlQQMpJTQ(Sm8mN83HsEmUZZr7UJyGOSiU0UhpLhEEkIrBLR7JoerFjhKFLxuGVdBU1ok03WhsVjgvMHI2KvIeiPWvJ2NL8TM9o1YtWM8kJi7OdVfiDOY2xXxw1zXx85DqC0os08GZ)64Dylb7jrpZPo7fcCMRtTdTR)BYBJwcZxB2JPp6E86sU6urtDvwk6YL6ku8y8z8uge6nqUNkJeSlUxqOXLJcG0hPzCtDruCDDCY3mWUSoDoOn9xAa9Umkxq2LpNH2op7nhrNRZBVEhnyxwhDsyrN3YzrTJjZE0cSRx8sRdT6BUcP9r8oU2EeG7IzCGWFB64Cgjm4O6mCWIRmmJCzDtYsVSv9zkg(7dTOPQooBhITvEhJqkoWf8lL9hsw4w0T)N7XuIqTiThKZc6ScsV4Y5MUARCtJg(OGBEZ4eukUlS5kBcR9V3NuFLFjHykZFqR7aZ(8umImxrWYDVqcO8E0odUeNpBpHXIQqL4)BVlVfkY)d96RlDTOOBFWqmwzgPY2InSJwnbYIfQtmf(Wb(F)yw92SDxUusbd5AcaNCe)MrcVF7KAH6g79acGj(WFuOLhKGbckVzhQkkp7UTMCmZTpj(uYw4mQbnpu5Nlqc5IVfF5XjK1Cio2WpaMbqShvD11R69Pk)yh4RIVs9Ujfv1yiTqoCHjEoPfGbhfI(0zZgdo77NCDWK5xhVeV1BXeJxDR)BksAQU(JJ1lWIz4)FqR(cZ0UPk5gKjkZl(aMPoMQTkcsZq2qZ8HswgahYrNEuh2j6J3h)VW21MXxLGfvh4)B8g7IJQI3GwQrGkIi96l5mUTO8u6B264SPKATKtN0NWmnnsGdkZL5Cuj27GPicfMY32uw5kqCNr5ZLEOSD43obFx8UZDTdtVj6gYHf5fjVpUrD7s6cA24frEwhKJ6lgZMWBnx0KPWLBTyUOlgskhNFzESzSl1fzgLRNuGxkLyANUhGw0h6AH2DXieRV(WDycr(Z2QpHeq4ZkhFrfvdJVFAjvWQ9eFU(LLsrJ)tcbREmBpIYFeja9IuBngenlGClQE10Skc3kDP4MtvuUpy4ggEpYYj5xGEL2NKTrx6LWQtDbzZF0(5i1d97ePaZLTVYqjpxt2kjpwi5cHomnTOJLi4UTjp6EkSXRbSiGGTlLuuKtwSiDlUVRVC(zeBeW204i6h0egDInXxQvmbX17CXtNwX55fps1FEnklg4AbJt85MM1JixoSagjVvQ7Sr4yKEiUmJGDwjm8awzlLAcMoXIYQIESOSElT2iE)(MsegcpeN3GWSOfMZoYb1HJKSSCSyfZYqPX1fLprYYFs2E8gCqNH2rzDeTG2NIYy30u(u3njXcwqoZGD1vNL0uI3pETWYekwjlts2hDBErrAeDh7pH1TNnjuLQuBHsDSIYS9CUa3Hf5cTR2mqA8TJ43wg5oGoH7ZVD297lXlCsJQWb1K29eZS((oEzFey8NHEcMSDQ(iQS7U0jFwAro5CAWALfjz1prvgwqYb27ykz8P(sHn(wTfRWXcdiIKR86TldM9ksdbomLPEIVfMA5s6)hwHJTSoh7GMKjt8Zt8ItmXC3tYoTOuHDJiXNNW9nsKfoOYHflmVu9YdMwuIT5(TVC9hDiRWZjxGh)0njKNe))zZM5(4S0isHhMIibWwxrpysor2J9)Qy5C2jBNNSD(A1gWjBNdJVzX25S)SB8Co0iD95hmshUT0UzGf1kRZcJgEAVPvLPLVGQRygMjr2vA8hIVfIfw7sY3MmHWybkoa6DxtCMETAzxdxOZsVN65U6)R16bpS3YNQn2RtWKDM2IhY0aQn1aof0Hmryfn6Kw10QWa(KadRmPhjN0eSYMSYIEIbN3LbnrfF6GHHZngITbx6ZdTYNvhjNL68WR0zDdfHxAZdUAI9BW7SDDuhBBst7dLZAiwxCAPuLNWrXrPj71inMktwhrYLIm9T8RsKvjLEPhRrSHu5XAkKYLASLXyYQ0yviyQ0ILLtqvwSkL6lLytVpfIcvsmOsBlFiWkh2AGmmJTHuPW2cWroNfMQmyT4dywlbklk2DTujW6(SyL(R6l6zL)Qn3muQVtsL(QoqaL2lJY2RSxnoQC9MWiHEL8QRLz)83Tw5UQedQoEyVluL66yM8MOYC1mxA94BSbF)QexnJwcLE70wkR68o)Q8wve2vQTtl8gsL2Qcn6oAfmt30zDNk5XuxixqXpq2vK0bbYVM6zaElAB2Uu3d)g6EElAQ6QXenCWQ9hDrbqIDU4G5R)X2Lg4fVy(yD61F6ZR0fvLz7vqXmf2Hos4t5CeEBz9hy4CHeMXutGYeL5R)joDZrpGOblIjeWJErlRIx7hgNPI5SQv4HHg5yRdsQ4MFyhK00KTb7G4wsrROdk5b3i(kJ)w4OYHuctsMyYaBICpqCOxJlTJTqjUecvfRbztLkR9A72Wwu9C7LGLnSjqeEvddThiOYe2VrvlTaUhyvFST6DbxCQg9AotWTjn57mTbTQbrxxIyiLcihoJPu1svM0wiMBYq5PD1bw89yYZJs4GOr6LHxKP2IhwREl0QMA6n4qq4ZNBSGq3OvqNZiL2e3M4nLJ3De6QRphWq2hTZ(f5(hMgNutGiYETWZztMkfEPPJUbxXpNYXIrDjy7znFM1sZ5nO4q(8acuzTZxI0H4jsq(zhnNtrLtFGyz8jvwJGOf6dc7W9X7ILQArz6kw5I9VA7xCWi5yJA5TpNxpt7cTlnkzVWr2bF2oheKdxEPrBiDJa5yrjhpA7PSUP(TOre2Mfyvk45bkcyxr(4BP8G(pVcM)OdcPSG9VOAy5Xpr3ZJ5JKJFGEhmokWoHFjCws2HHXIT0jleqpqsjJn4uvyR1JG1dn1(XIUeqVtch4foy(gw0GHYHzl0xB8LRxyz1X7oxOUzao(1ogh7YsBlLRv0AOZWd2x5aV78vl)sxyGSNr0uw7UKwkwAnUWusE8JYqIEfvej8yqaI(ia4HwFfc7ZKeTLn26vx)5vT6Nyddr0r2KLlfPPIPlWvug9POTLRx4ncpfRHjB8BGlINjUJtSaZaZ)ZJJbpvtqWD22gjV2UU9Nnys(D9Q5Q6Mg5oJE2X8JPm9sEc73ikgR5CTusGEHNTN)552n5ONzHEtyZp(oxhTWGyF7TJSqNB3zFEUdNdhm5gAMIaAoS85aS05Qpo3y9XnEPtx(HdWe3i0xf2WNZ6k(pLrpsxTifbU)YfhXUyt1oi5YHaWK5yZoYRkwo3yjPEyMF5BWuQ07yvW6lNK9NK9dw2NTdpSpepGmFW)ai7iaBpiCUdDYK9hyMgzRd887C15xSA1C6FSpbhYFXvK0BO04jes(XNwzMxpxQKZ)Y1NFPAMnes60riFI9(U6hNdgSrlFMLU2cN6rDARwkilyDo(TtDUpc3K16bSZoYcI43Jppsjkt2ZoVCDhyjd3tH3nSIhwIaT6Xd999PoCF9xqXbpLo2LwSeGGp3WxUImwdGzVkl3y5flVol8yJSYJCjilnMpxfJSIHNxQYs2dy0zv8zcf2K6buAVHnOpdfTSVQzbmMtw5lRGTPPqMLi6ZrjnlRm)cxCZsGzIkZzjAoIcE2SQF2eu6ZWbKXm8p4IGgmqn5DG4SCOLJUHz5EskmAfVRtxjslpZFwkwAPHCQkBAzo)akGAfT2PQuQLi7euu12MNV9kVAzJ4pNfATSb0x3LCTewFTw81sG8LSmSvTb)kQGSLTX8N(sZ2FjLBoJD4o2I0wwW9AOCT1r00w42s0FVzN0Y1gCi5cfEOsjX2OB9FiKUJSW)eV1p06b7j6WqYn108Z(2zGXYofeumg2PGE(KPo)t(4OZZtazFCsNIp3)8WjbWPk5KJL7heGNUKv(SbBVtE5ecodzU0B86orMguy9ltMEJbNj2e(NxhNz20BqmKeDcIlN5yCKWQZc9leQCNiu)(5xBuG4f4hEoFvBdbdJjtPbGv5eNov)y0jhCZlWplDYlwEL9duNe4os)u1jngt4pADMxQ1XvdmtSEpsYbZYCSfsMz9EGKcYv(vmLPwVPl3X0r5h3oLinoE)m3jZPEr(bVtcchRF67KLCtWpcEkRAow)C4jnmhHFy8SYxEtKPyVNDVO)y5j7G4T1pBEsy)TYpGEw81i7xzMIRNb8tPN0y9k)hvp)mOSqY(Hr6T(gSfSkmjx)BFC1h)85N)PvRwDX6BizoRA9VV(g8tJ)p)25K)nVIBx)xxFddh4)RqcYWpCjosIYSy8)IcotPHADnEOaOwN8ZFs9jas1ol9NsxOqjPTiS(gBj6QFyn(uIyqj5bdi7bbKpmY06sRtRF7Ylda8tAUWiG7Z2556j1AszLRVryndrhVJtimWey(JUHPwESEgrA)yta7pzhSgkhpHfG8BoPG3q(Ui48VyxX8Iv6tsA(lSRqAixxMs2fbaNVY)LgIBL3NveUZ0ffbQMvvqWpEPpJLZ8ejAvSl9uyHDdp)uIgEjOs188lfQ6SHtaLQHEdGAaQl6QgMXkbb2DqiHG2TBpDdUdZ4)4i0vTMERGYVffPQ207HvFoTeHfleiVsTfL(QgJ7cfrk)pwhHHKvl6yRABTtdUptwEoW2tOviz0IcmvJPTatnlwIOtw6dLmlA8AQwkBjpl5uUikDYiKhlkjHIO00shU2wqPWIoibfOPYwi8i7v0XiKiqLda3uIROKKAPr1JVkp2ssPecPJ5nIMElrusgfvtk9bbuT12W5zcROJbKXa18l5JDQGYvfD0)rF4J2thvpKPxtLhczqqi)g6JOEoQO06VyhTwZ(K46h5RlH3pTYhocukO6hK2)wM4qlPbyggsmLuMPoYPMY7CtrNBF0oJZoUp4xQNe8L1NLlvMmK5M2udjIQrKCNjiTu95LIcC1WNAbonhrhru3LtQqskffXqgiPv8ObNEEx5JdS0hPGcYI6gPYAZk6cUkidRmiPWekkTYS9ayB01vNZkImKsI8ivtKuEdOtdFeHUzt2r(akpskOHIWKusHdgQoKO(uPKeWDbu8PMbN3vj56Bel0sIjFYGb5MZuYtetDYu2eCPaXHpjtJD49(w5Tv3MumzNsx8PPajAPqZfyeY7LcEG81afjsRU)00hD9Ur6sXkKxgMZbjy6kmMjO96gCtFrTtgqNtGH9ByprANkbqx3LJSqA7UgXgKNjyRVG9SINXUXlCN0mmNZdwK(t2xIZzqoBdVJTVzOHT(9Kim0Q2dGCEblZ9RLQ82r(DjKls5oL5qv77CIoL91xrDfOdQ(WXTZ(AKvcUp3jXcIz1HX2WFF264VV4k6q58tBxBHiuyxXNwa8O6IBhL2424DPFdTZDXJ)9sOmqOS1UqyVtA7bEu9h4GBqWpNDiy)BrWdShbpOMeSVDj4NV2e8ZyFc(aWwyFXtcXOwO)r6cDODrPUR6GwPpL9qyaM)em1H3uMXekeCVD1t)(E2Cx9OTcRpFnKAJlv332RTj6e3rHpc(QhIKqncLUoim3NQjjL6UyFfkP0Lf(3VHn2WHdQJdpKgS5yeEK5MNYoO8)oQiuhX6IG6sQ)PjOxIKckVbCHTGGkaj1Zw)SfUH26BhTnSwA7qwYTeON2(I3uBTVjOpdLoLtAg)zxZak7qDDX4HAH)1D)qEYtSlHx6FUC6h9wKeyFs23gLmfxG18L6QF7WYz7tMoyoQgm2burusyN(T(qkwoe9yfSgtQzNtt3NyY6tF)hN((pOG)03)bimZo99FC67)403)XKIQoB41N((po99FC67)O403)XPV)Jy9pidUkXPV)JtF)hN((po99F0JQj(lPqNxF67)q0P3PV)JtF)hN((pcbQoKOVI)(pGDfix8)bLL8EGV3qWgU(Epg2iLsJ2tCGWtBCSxXn5gZ8luWSIUVu7b3S(ju)U6PH7aTnoGmkhwNTMQYgsW)HtEi)zMI7pCQBF)(tw2OhFY9ciD0atv7jboSmuF0Bx3ea7r6GTK16rZYnHkFZKTJKd7ot2p)Oxo722ZA8nk9RBXn1AiZ2JEY4xR8MGBxjB2R0D7xV92u(UHqLJeq7tkWN2U9nfvbLa6jT)zlAg3NuL7rwPFXqQu6Zdi51HO(PRQ5n(RdnR265fC6bKdFr(KMD)a1OYZoe6b30fqQ3hzBfNoMqBMboD8hTUmofpGLSN5u0p8MoEi5OhaSG5v3wA7xiRnbL3EOHekjD6PY34arPP9EsoDyGcV34YyUwEq53hAGdlQFM)7qY5p04g02bKPGPZbaAyU0XEazKXYzdy1vc3XTXJlakXtQhxGge888cGMXqg1SDechT(Dofro(uO5mGGBZ59tnJh1a43WS1SR7v)qNUBzhhnqWD)CX182oschPtr)uc4aaSTO3pWMpMcittqmY3kNtbKG1rZ5yXKC2fwLdwoodiZMMoodOVb8HEYa6Yepppdion0bgODeht9mzqNXb0Sa0qVrpOYElNP4q1)(WoDOHS1R1H0LvG9PTS3w(TTEeMY(Yof7Gz13zoRetcHFnjiBP)BcYi3NCCu0lumVnxrlqTwV1xOnBpHxJQqL4)BFOcluuweZI9sJl78j0fWJhWysHmjnaArtCgotNxmjqAsXfbx)7YkSgBF)05Ml3NUNocPieSXlzL1lMJrfoVRJSWp0PLsYbaqH0iQGrx(h5Mun1ABSPUg(N8G9yzS0EBCuVqlANc5XjKv)Tn3kLpdKoNsYp2HdCdkxPEB5pKM24XM4PTPq4a7zwGHWXHE4n4l2CB8FKqqlFHC2E884r6Egla9Wjm57M9KBqM7S4FgYK3Oiw8dUhSRC1QSziMdwugK1dWrY1PR2nVik93h)V6)is3JLShoW)JySbLOQ4nOLAuOIOcqQIa2tUfLNsF32qi4veq7xJkTgluPb9ZAZfRWVTxsN932uwzFVx3IkXozvd7(cxo45cEu2omftWpg5CWh(M8U01MlBhpCOkvBh9ObFM1T7LJ(Ar3h3ym1C9YdWtMI8Q0XcA3K8MpJwNGQBhED3U1zYIU9eqfz8lZdOMDPUWPPs)Kc8s)et54Pvjv3UvWRD72RRWEc1hr8tnDO3S9IAlTEOPYkHqM48z9TZ1YGTqflawQ6umocM6PaH6rCmJfKpRQhZ2JyfgTHHIEtMXwdAblaJ(q9Y9vlNq6suwm19wI3XWlswfR8g0l1(O8KVqVgw7TBNv8NTFcl1(IOpoV)fbOihK7oWGqgWIzpwl72fLwhSqeSDmjHyuAYP9xjYTSk1GTo29XplER2ph5ZpJANc20kht)GMaQtuk(sTIolT8o2nOtS488IhPAvViId3EOutCSOWAORGmYyMBIRmkS)zxXnWcENq4upYt2atsj4N0FBJiG(V4N6U1EsaoSGgSHyYK4H48g06W6peE0Oh7BSCgAnEE1Bjjlut2hDBErrAen1rpj2y4ghzPRQSqP(6LoBFlFqO(E76)a60M0d343wg7UaprcyVVByTDd6QPD4JmZAtjKfdvwAro5eH3qlp36NoJ1UIYUh9oPwZWsPgWkwXRRP2T7U6TldNblsebEmJTEIZfOQjVJgUWyRnrSuKLPc7grIppL)BKklCqgs3FbSe5T17mTlVwU0j(XpDtc5jxU0E)9WSHvNn2gdMxNDYa7jdSVQntCYa7q5CwmWo7Kf2LZHgPRpxODGlsiUP1(jXGBZYgTbv6vpy(fuRDP5wE5vACiIZgIXwhsZ3MCbp4b))dPWa0Qlau96LaA0pXZHhfI(VH7EJrOTqeshpvLm6MjA0ntemV6OBMislihRdjYOBMOr3mrJUzIOdBrNr3mruX9UZOBMOIgDZen6Mjcdh7OBMiuT7r3mrWSMr3mrWdyhDZebjoB0nteUS4r3mrLm6MjA0nt0OBMi62MjIWzZGwSfjxUf4XOfygjGn9kUG9i1SZmNmRlbnCl)IsTmq3raGKooap]]
)

-- (1.0.0 settings) each priority's stable id: the store keeps its setting values under it, so a renamed pack keeps
-- them. Hand-written, never changed.
spec:RegisterPackIDs({
    ["Feral (wowsims.com)"] = "druid-feral-wowsims",
    ["Balance (wowsims.com)"] = "druid-balance-wowsims",
    ["Guardian (wowsims.com)"] = "druid-guardian-wowsims",
})

-- The hand-built lists the wowsims.com packs replace (wowsims packs plan, P9): a saved choice of one falls back to the
-- spec's default.
spec:RetirePacks({ "Feral", "Guardian", "Balance" })
