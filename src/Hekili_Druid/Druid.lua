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
            settingsPage = true,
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
            settingsPage = true,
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
            settingsPage = true,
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

-- A per-rank value at the highest known rank, else the first rank's (nothing known yet); `id`, a cast's own spell ID
-- (the belief's `cast_id` at its success, 0 elsewhere), picks that rank when it is one of the list's.
local function byRank(values, ids, id)
    if id and id > 0 then
        for k = 1, #ids do
            if ids[k] == id then
                return values[k]
            end
        end
    end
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
    improved_wrath = { 1, 16814, 5 }, -- "Starlight Wrath" on Forever (hotfix 114344): Wrath and Starfire cast time
    genesis = { 1, 1223081, 5 },
    moonglow = { 1, 16845, 3 },
    improved_moonfire = { 1, 16821, 2 },
    natures_majesty = { 1, 1223082, 2 },
    natures_reach = { 1, 16819, 2 },
    improved_entangling_roots = { 1, 16918, 3 },
    natures_splendor = { 1, 1223083, 1 },
    insect_swarm = { 1, 5570, 1 },
    vengeance = { 1, 16909, 5 },
    improved_starfire = { 1, 16850, 2 },
    improved_natures_grasp = { 1, 17245, 2 },
    natures_grace = { 1, 16880, 1 },
    eclipse = { 1, 408248, 3 },
    dreamstate = { 1, 408258, 5 },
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

-- The belief's `cast_id` (Families/Now.lua: the cast's own spell ID while its success is priced) in the sim: 0, the
-- forecast casts the top known rank (Starfire's `spend`).
spec:RegisterStateExpr("cast_id", function()
    return 0
end)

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
spec:RegisterStateExpr("feral_bear_field", bearAreaFight)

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
        if
            health
            and health * 100 <= state.settings.frenzied_regeneration_health
            and state.rage.lo - action.maul.cost < 10
        then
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
            setCooldown("feral_charge_interrupt", 15) -- one spell: the variant's cooldown too (Spec/Abilities.lua)
        end,
    },

    -- Feral Charge (Bear) as a kick (its 19675 effect interrupts; the owner's kick probe 2026-12-01 interrupted a cast
    -- with it): its own key on the Interrupts toggle, Guardian's gap-closer line keeps feral_charge. Owner 2026-12-01:
    -- "only if the player is already within the valid range since it can't be used in melee": the client's own range
    -- answer must be a plain true (DB2 1238122 / 16979: MinRange 8, MaxRange 25; inside 8 yd the client answers false),
    -- an unknown answer none.
    feral_charge_interrupt = {
        id = 1238122,
        variantOf = "feral_charge",
        copy = { 16979 },
        cast = 0,
        cooldown = 15,
        gcd = "off",

        spend = 5, -- Bear Form's (its only form); a variant is never tracked, so no usable answer of it is a rage rung
        spendType = "rage",

        startsCombat = true,
        known = knows(FERAL_CHARGE),
        form = "bear_form",
        toggle = "interrupts",
        debuff = "casting",
        readyTime = state.timeToInterrupt,
        priorityInterruptRange = { 8, 25 },
        priorityInterruptBlocked = feralCrowdControlled,
        usable = function()
            if controlledTarget() then
                return false, "target is crowd controlled"
            end
            if not state.pve_priority_interrupt then
                return false, "reserving the interrupt for a priority cast"
            end
            local inRange = C_Spell.IsSpellInRange -- nil in a client without it: no answer, no line
            return inRange ~= nil and inRange(1238122, "target") == true, "not inside its range"
        end,

        handler = function()
            applyDebuff("target", "feral_charge_effect")
            setCooldown("feral_charge", 15)
            interrupt()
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
            spend(combo_points.current, "combo_points") -- the spend fact: the points go only with a landing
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
            spend(combo_points.current, "combo_points") -- the spend fact: the points go only with a landing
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
        -- 3.5 s less Starlight Wrath (0.1 a rank; hotfix 114344, wowsims b57a61d659: its cast-time row names Wrath and
        -- Starfire, and Improved Starfire only stuns) and the Eclipse cut, then Nature's Grace's 10 % cast speed
        cast = function()
            local t = 3.5 - 0.1 * talent.improved_wrath.rank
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
            -- the rank cast (wowsims's Balance casts rank 6, 9876, on purpose: cheaper), the top known one forecast
            return byRank(STARFIRE_COST, STARFIRE, cast_id) * moonglow(talent.moonglow.rank)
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
    desc = L["Hekili assumes you are always behind the target. Below 2 ranks of {spell:16966}, {spell:1082} is still preferred unless {spell:16870} makes {spell:5221} free."],
    width = "full",
}
spec:RegisterSetting("behind", false, behind, "feral") -- (lane SET-D) not Balance: no Balance line reads it
-- upstream's targetIsBleedImmune (owner L2035; the client gives no immunity), off by default, beside Always Behind
-- (owner 2026-12-02): the player turns it on for such a target (or with /hek set spec bleed_immune on). Guardian's own
-- Swipe line reads it too, so its page shows it with its own settings, not in the Cat Form card.
spec:RegisterSetting("bleed_immune", false, {
    type = "toggle",
    name = L["Bleed-Immune Target"],
    desc = L["Hekili treats your target as immune to bleeds: no {spell:1079}, {spell:1822} or {spell:1328617}, and {spell:1328618} or {spell:779} instead. The game does not tell Hekili; turn it on for such a target, or in a macro: /hek set spec bleed_immune on."],
    width = "full",
}, "feral", "guardian")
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
    name = L["Maintain {spell:99}"],
    spell = "demoralizing_roar",
    desc = L["Refresh Demoralizing Roar when it expires on your target. With Defensives enabled, also use it on groups already in combat and single dungeon enemies you are tanking."],
    width = "full",
}
spec:RegisterSetting("maintain_demoralizing_roar", false, roar, "guardian")
-- The health thresholds of Guardian's defensive lines, on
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
        name = L["{spell:5487} (Guardian)"],
        desc = L["These settings come from the Guardian priority. They apply only while you are in {spell:5487}."],
    },
    bite_energy = { name = L["{spell:1328618} Energy"], desc = L["Energy pooled before a {spell:1328618}."] },
    bite_when = {
        name = L["{spell:1328618} Timing"],
        desc = L["The combo points and {spell:1079} time a {spell:1328618} needs."],
    },
    builders = {
        name = L["Builders and pooling"],
        desc = L["When a builder that costs energy is used or energy is pooled."],
    },
    cat_form = {
        name = L["{spell:768} (Feral)"],
        desc = L["These settings come from the Feral priority. They apply only while you are in {spell:768}."],
    },
    energy_cooldowns = { name = L["Energy cooldowns"], desc = L["The energy below which {spell:1322605} is used."] },
    innervate = { name = "{spell:29166}", desc = L["When {spell:29166} is used."] },
    rage = { name = L["Rage"], desc = L["The rage a rage spender needs."] },
    rake = { name = "{spell:1822}", desc = L["When {spell:1822} is applied."] },
    rip = { name = "{spell:1079}", desc = L["When {spell:1079} is applied and refreshed."] },
    short_fights = {
        name = L["Short fights"],
        desc = L["The {spell:1082} and {spell:1328618} window for fights that end soon."],
    },
}
spec:RegisterSetting("rip_target_cp", 4, {
    type = "range",
    name = L["{spell:1079} Combo Points"],
    desc = L["The combo points {spell:1079} is applied with."],
    min = 1,
    max = 5,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.rip,
    spell = "rip",
    advanced = true,
    unit = "combo_points",
}, "feral")
spec:RegisterSetting("rip_preferred_cp", 5, {
    type = "range",
    name = L["Preferred {spell:1079} Combo Points"],
    desc = L["The combo points {spell:1079} waits for while one more builder still leaves energy for it, unless you have 2 points in {spell:16958} without {spell:1322605}."],
    min = 1,
    max = 5,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.rip,
    spell = "rip",
    advanced = true,
    unit = "combo_points",
}, "feral")
spec:RegisterSetting("rip_min_fight_left", 8, {
    type = "range",
    name = L["{spell:1079} Minimum Time to Die"],
    desc = L["No new {spell:1079} once the target has less than this left to live; below it, the fight-end {spell:1328618} is used instead."],
    min = 1,
    max = 60,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.rip,
    spell = "rip",
    advanced = true,
    unit = "seconds",
}, "feral")
spec:RegisterSetting("rake_min_fight_left", 3, {
    type = "range",
    name = L["{spell:1822} Minimum Time to Die"],
    desc = L["No new {spell:1822} once the target has less than this left to live."],
    min = 1,
    max = 60,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.rake,
    spell = "rake",
    advanced = true,
    unit = "seconds",
}, "feral")
spec:RegisterSetting("bite_min_cp", 5, {
    type = "range",
    name = L["{spell:1328618} Minimum Combo Points"],
    desc = L["The combo points {spell:1328618} needs without {spell:16958}."],
    min = 1,
    max = 5,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.bite_when,
    spell = "ferocious_bite",
    advanced = true,
    unit = "combo_points",
}, "feral")
spec:RegisterSetting("bite_min_cp_blood_frenzy", 4, {
    type = "range",
    name = L["{spell:1328618} Combo Points (Frenzy)"],
    desc = L["The combo points {spell:1328618} needs with {spell:16958}."],
    min = 1,
    max = 5,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.bite_when,
    spell = "ferocious_bite",
    advanced = true,
    unit = "combo_points",
}, "feral")
spec:RegisterSetting("bite_min_rip_remains", 4, {
    type = "range",
    name = L["{spell:1328618} Minimum {spell:1079} Time"],
    desc = L["The time {spell:1079} must have left on the target before a {spell:1328618}, without {spell:16958}."],
    min = 1,
    max = 20,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.bite_when,
    spell = "ferocious_bite",
    advanced = true,
    unit = "seconds",
}, "feral")
spec:RegisterSetting("bite_min_rip_remains_blood_frenzy", 4, {
    type = "range",
    name = L["{spell:1328618} {spell:1079} Time (Frenzy)"],
    desc = L["The time {spell:1079} must have left on the target before a {spell:1328618}, with {spell:16958}."],
    min = 1,
    max = 20,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.bite_when,
    spell = "ferocious_bite",
    advanced = true,
    unit = "seconds",
}, "feral")
spec:RegisterSetting("bite_fight_end_cp", 5, {
    type = "range",
    name = L["{spell:1328618} Fight-End Combo Points"],
    desc = L["The combo points of the last {spell:1328618} before the target dies."],
    min = 1,
    max = 5,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.bite_when,
    spell = "ferocious_bite",
    advanced = true,
    unit = "combo_points",
}, "feral")
spec:RegisterSetting("bleed_immune_bite_cp", 5, {
    type = "range",
    name = L["Bleed-Immune {spell:1328618} Combo Points"],
    desc = L["With Bleed-Immune Target on, the combo points {spell:1328618} is used at; builders stop there."],
    min = 1,
    max = 5,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.bite_when,
    spell = "ferocious_bite",
    advanced = true,
    unit = "combo_points",
}, "feral")
spec:RegisterSetting("bite_energy", 75, {
    type = "range",
    name = L["{spell:1328618} Energy"],
    desc = L["The energy pooled before a {spell:1328618}."],
    min = 1,
    max = 100,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.bite_energy,
    spell = "ferocious_bite",
    advanced = true,
    unit = "energy",
}, "feral")
spec:RegisterSetting("bite_energy_blood_frenzy_1", 85, {
    type = "range",
    name = L["{spell:1328618} Energy (Frenzy 1)"],
    desc = L["The energy pooled before a {spell:1328618} with 1 point in {spell:16958}."],
    min = 1,
    max = 100,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.bite_energy,
    spell = "ferocious_bite",
    advanced = true,
    unit = "energy",
}, "feral")
spec:RegisterSetting("bite_energy_blood_frenzy_2", 65, {
    type = "range",
    name = L["{spell:1328618} Energy (Frenzy 2)"],
    desc = L["The energy pooled before a {spell:1328618} with 2 points in {spell:16958}."],
    min = 1,
    max = 100,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.bite_energy,
    spell = "ferocious_bite",
    advanced = true,
    unit = "energy",
}, "feral")
spec:RegisterSetting("bite_energy_reduced", 60, {
    type = "range",
    name = L["{spell:1328618} Reduced Energy"],
    desc = L["The lower energy pooled before a {spell:1328618} at 5 combo points."],
    min = 1,
    max = 100,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.bite_energy,
    spell = "ferocious_bite",
    advanced = true,
    unit = "energy",
}, "feral")
spec:RegisterSetting("bite_energy_clearcasting", 45, {
    type = "range",
    name = L["{spell:1328618} {spell:16870} Energy"],
    desc = L["The energy pooled before a {spell:1328618} while {spell:16870} is up."],
    min = 1,
    max = 100,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.bite_energy,
    spell = "ferocious_bite",
    advanced = true,
    unit = "energy",
}, "feral")
spec:RegisterSetting("bleed_immune_bite_energy", 95, {
    type = "range",
    name = L["Bleed-Immune {spell:1328618} Energy"],
    desc = L["With Bleed-Immune Target on, the energy pooled before a {spell:1328618}."],
    min = 1,
    max = 100,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.bite_energy,
    spell = "ferocious_bite",
    advanced = true,
    unit = "energy",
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
    unit = "energy",
}, "feral")
spec:RegisterSetting("builder_energy_ferocity", 65, {
    type = "range",
    name = L["Builder Energy (Cheap {spell:1082})"],
    desc = L["The builder energy instead while {spell:27851} is up, in a build with {spell:1322605} and neither {spell:16958} nor {spell:16966}."],
    min = 1,
    max = 100,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.builders,
    advanced = true,
    unit = "energy",
}, "feral")
spec:RegisterSetting("builder_energy_howling", 70, {
    type = "range",
    name = L["Builder Energy (Fast Cooldown)"],
    desc = L["The builder energy instead while the cooldown of {spell:1322605} is under 8 seconds (the {item:272427}), in a build with neither {spell:16958} nor {spell:16966}, outside a short fight."],
    min = 1,
    max = 100,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.builders,
    advanced = true,
    unit = "energy",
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
    unit = "combo_points",
}, "feral")
spec:RegisterSetting("short_fight_rip_remains", 2, {
    type = "range",
    name = L["Minimum {spell:1079} Time"],
    desc = L["In a short fight with {spell:1082}, the time {spell:1079} must have left on the target before a {spell:1328618}."],
    min = 1,
    max = 20,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.short_fights,
    spell = "rip",
    advanced = true,
    unit = "seconds",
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
    unit = "seconds",
}, "feral")
spec:RegisterSetting("shifting_power_energy", 53, {
    type = "range",
    name = L["{spell:1322605} Energy"],
    desc = L["{spell:1322605} is used at or below this energy."],
    min = 1,
    max = 100,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.energy_cooldowns,
    spell = "shifting_power",
    advanced = true,
    unit = "energy",
}, "feral")
spec:RegisterSetting("howling_shifting_power_energy", 48, {
    type = "range",
    name = L["{spell:1322605} Energy (Fast Cooldown)"],
    desc = L["{spell:1322605} is used at or below this energy instead while its cooldown is under 8 seconds (the {item:272427}), in a build with neither {spell:16958} nor {spell:16966}, outside a short fight."],
    min = 1,
    max = 100,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.energy_cooldowns,
    spell = "shifting_power",
    advanced = true,
    unit = "energy",
}, "feral")
spec:RegisterSetting("low_mana", 1400, {
    type = "range",
    name = L["{spell:29166} Mana Threshold"],
    desc = L["{spell:29166} is used below this mana."],
    min = 1,
    max = 10000,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.innervate,
    spell = "innervate",
    advanced = true,
    unit = "mana",
}, "feral")
spec:RegisterSetting("mana_cooldown_min_fight_left", 15, {
    type = "range",
    name = L["{spell:29166} Minimum Fight Time"],
    desc = L["{spell:29166} is used only while the fight has at least this long left."],
    min = 1,
    max = 300,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.innervate,
    spell = "innervate",
    advanced = true,
    unit = "seconds",
}, "feral")
spec:RegisterSetting("bleed_immune_swipe_rage", 30, {
    type = "range",
    name = L["Bleed-Immune {spell:779} Rage"],
    desc = L["With Bleed-Immune Target on, the rage {spell:779} needs."],
    min = 1,
    max = 100,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.rage,
    spell = "swipe_bear",
    advanced = true,
    unit = "rage",
}, "guardian")
spec:RegisterSetting("rip_target_cp", 4, {
    type = "range",
    name = L["{spell:1079} Combo Points"],
    desc = L["The combo points {spell:1079} is applied with."],
    min = 1,
    max = 5,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.cat_form,
    spell = "rip",
    advanced = true,
    unit = "combo_points",
}, "guardian")
spec:RegisterSetting("rip_preferred_cp", 5, {
    type = "range",
    name = L["Preferred {spell:1079} Combo Points"],
    desc = L["The combo points {spell:1079} waits for while one more builder still leaves energy for it, unless you have 2 points in {spell:16958} without {spell:1322605}."],
    min = 1,
    max = 5,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.cat_form,
    spell = "rip",
    advanced = true,
    unit = "combo_points",
}, "guardian")
spec:RegisterSetting("rip_min_fight_left", 8, {
    type = "range",
    name = L["{spell:1079} Minimum Time to Die"],
    desc = L["No new {spell:1079} once the target has less than this left to live; below it, the fight-end {spell:1328618} is used instead."],
    min = 1,
    max = 60,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.cat_form,
    spell = "rip",
    advanced = true,
    unit = "seconds",
}, "guardian")
spec:RegisterSetting("rake_min_fight_left", 3, {
    type = "range",
    name = L["{spell:1822} Minimum Time to Die"],
    desc = L["No new {spell:1822} once the target has less than this left to live."],
    min = 1,
    max = 60,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.cat_form,
    spell = "rake",
    advanced = true,
    unit = "seconds",
}, "guardian")
spec:RegisterSetting("bite_min_cp", 5, {
    type = "range",
    name = L["{spell:1328618} Minimum Combo Points"],
    desc = L["The combo points {spell:1328618} needs without {spell:16958}."],
    min = 1,
    max = 5,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.cat_form,
    spell = "ferocious_bite",
    advanced = true,
    unit = "combo_points",
}, "guardian")
spec:RegisterSetting("bite_min_cp_blood_frenzy", 4, {
    type = "range",
    name = L["{spell:1328618} Combo Points (Frenzy)"],
    desc = L["The combo points {spell:1328618} needs with {spell:16958}."],
    min = 1,
    max = 5,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.cat_form,
    spell = "ferocious_bite",
    advanced = true,
    unit = "combo_points",
}, "guardian")
spec:RegisterSetting("bite_min_rip_remains", 4, {
    type = "range",
    name = L["{spell:1328618} Minimum {spell:1079} Time"],
    desc = L["The time {spell:1079} must have left on the target before a {spell:1328618}, without {spell:16958}."],
    min = 1,
    max = 20,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.cat_form,
    spell = "ferocious_bite",
    advanced = true,
    unit = "seconds",
}, "guardian")
spec:RegisterSetting("bite_min_rip_remains_blood_frenzy", 4, {
    type = "range",
    name = L["{spell:1328618} {spell:1079} Time (Frenzy)"],
    desc = L["The time {spell:1079} must have left on the target before a {spell:1328618}, with {spell:16958}."],
    min = 1,
    max = 20,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.cat_form,
    spell = "ferocious_bite",
    advanced = true,
    unit = "seconds",
}, "guardian")
spec:RegisterSetting("bite_fight_end_cp", 5, {
    type = "range",
    name = L["{spell:1328618} Fight-End Combo Points"],
    desc = L["The combo points of the last {spell:1328618} before the target dies."],
    min = 1,
    max = 5,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.cat_form,
    spell = "ferocious_bite",
    advanced = true,
    unit = "combo_points",
}, "guardian")
spec:RegisterSetting("bleed_immune_bite_cp", 5, {
    type = "range",
    name = L["Bleed-Immune {spell:1328618} Combo Points"],
    desc = L["With Bleed-Immune Target on, the combo points {spell:1328618} is used at; builders stop there."],
    min = 1,
    max = 5,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.cat_form,
    spell = "ferocious_bite",
    advanced = true,
    unit = "combo_points",
}, "guardian")
spec:RegisterSetting("bite_energy", 75, {
    type = "range",
    name = L["{spell:1328618} Energy"],
    desc = L["The energy pooled before a {spell:1328618}."],
    min = 1,
    max = 100,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.cat_form,
    spell = "ferocious_bite",
    advanced = true,
    unit = "energy",
}, "guardian")
spec:RegisterSetting("bite_energy_blood_frenzy_1", 85, {
    type = "range",
    name = L["{spell:1328618} Energy (Frenzy 1)"],
    desc = L["The energy pooled before a {spell:1328618} with 1 point in {spell:16958}."],
    min = 1,
    max = 100,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.cat_form,
    spell = "ferocious_bite",
    advanced = true,
    unit = "energy",
}, "guardian")
spec:RegisterSetting("bite_energy_blood_frenzy_2", 65, {
    type = "range",
    name = L["{spell:1328618} Energy (Frenzy 2)"],
    desc = L["The energy pooled before a {spell:1328618} with 2 points in {spell:16958}."],
    min = 1,
    max = 100,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.cat_form,
    spell = "ferocious_bite",
    advanced = true,
    unit = "energy",
}, "guardian")
spec:RegisterSetting("bite_energy_reduced", 60, {
    type = "range",
    name = L["{spell:1328618} Reduced Energy"],
    desc = L["The lower energy pooled before a {spell:1328618} at 5 combo points."],
    min = 1,
    max = 100,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.cat_form,
    spell = "ferocious_bite",
    advanced = true,
    unit = "energy",
}, "guardian")
spec:RegisterSetting("bite_energy_clearcasting", 45, {
    type = "range",
    name = L["{spell:1328618} {spell:16870} Energy"],
    desc = L["The energy pooled before a {spell:1328618} while {spell:16870} is up."],
    min = 1,
    max = 100,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.cat_form,
    spell = "ferocious_bite",
    advanced = true,
    unit = "energy",
}, "guardian")
spec:RegisterSetting("bleed_immune_bite_energy", 95, {
    type = "range",
    name = L["Bleed-Immune {spell:1328618} Energy"],
    desc = L["With Bleed-Immune Target on, the energy pooled before a {spell:1328618}."],
    min = 1,
    max = 100,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.cat_form,
    spell = "ferocious_bite",
    advanced = true,
    unit = "energy",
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
    unit = "energy",
}, "guardian")
spec:RegisterSetting("builder_energy_ferocity", 65, {
    type = "range",
    name = L["Builder Energy (Cheap {spell:1082})"],
    desc = L["The builder energy instead while {spell:27851} is up, in a build with {spell:1322605} and neither {spell:16958} nor {spell:16966}."],
    min = 1,
    max = 100,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.cat_form,
    advanced = true,
    unit = "energy",
}, "guardian")
spec:RegisterSetting("builder_energy_howling", 70, {
    type = "range",
    name = L["Builder Energy (Fast Cooldown)"],
    desc = L["The builder energy instead while the cooldown of {spell:1322605} is under 8 seconds (the {item:272427}), in a build with neither {spell:16958} nor {spell:16966}, outside a short fight."],
    min = 1,
    max = 100,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.cat_form,
    advanced = true,
    unit = "energy",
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
    unit = "combo_points",
}, "guardian")
spec:RegisterSetting("short_fight_rip_remains", 2, {
    type = "range",
    name = L["Short Fight {spell:1079} Time"],
    desc = L["In a short fight with {spell:1082}, the time {spell:1079} must have left on the target before a {spell:1328618}."],
    min = 1,
    max = 20,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.cat_form,
    spell = "rip",
    advanced = true,
    unit = "seconds",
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
    unit = "seconds",
}, "guardian")
spec:RegisterSetting("shifting_power_energy", 53, {
    type = "range",
    name = L["{spell:1322605} Energy"],
    desc = L["{spell:1322605} is used at or below this energy."],
    min = 1,
    max = 100,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.cat_form,
    spell = "shifting_power",
    advanced = true,
    unit = "energy",
}, "guardian")
spec:RegisterSetting("howling_shifting_power_energy", 48, {
    type = "range",
    name = L["{spell:1322605} Energy (Fast Cooldown)"],
    desc = L["{spell:1322605} is used at or below this energy instead while its cooldown is under 8 seconds (the {item:272427}), in a build with neither {spell:16958} nor {spell:16966}, outside a short fight."],
    min = 1,
    max = 100,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.cat_form,
    spell = "shifting_power",
    advanced = true,
    unit = "energy",
}, "guardian")
spec:RegisterSetting("low_mana", 1400, {
    type = "range",
    name = L["{spell:29166} Mana Threshold"],
    desc = L["{spell:29166} is used below this mana."],
    min = 1,
    max = 10000,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.cat_form,
    spell = "innervate",
    advanced = true,
    unit = "mana",
}, "guardian")
spec:RegisterSetting("mana_cooldown_min_fight_left", 15, {
    type = "range",
    name = L["{spell:29166} Minimum Fight Time"],
    desc = L["{spell:29166} is used only while the fight has at least this long left."],
    min = 1,
    max = 300,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.cat_form,
    spell = "innervate",
    advanced = true,
    unit = "seconds",
}, "guardian")
spec:RegisterSetting("bleed_immune_swipe_rage", 30, {
    type = "range",
    name = L["Bleed-Immune {spell:779} Rage"],
    desc = L["With Bleed-Immune Target on, the rage {spell:779} needs."],
    min = 1,
    max = 100,
    step = 1,
    width = "full",
    section = SETTINGS_SECTIONS.bear_form,
    spell = "swipe_bear",
    advanced = true,
    unit = "rage",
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
    20261204003,
    [[Hekili:S3ZEVnoYV9zj)JRDZ2eNx7T3H4fOfhAXv0EOO56)ATkwJJvJSLQKCsZpySF2lNhsAE)qw2j7wFa3DXsZqYHdhsoKCgn)Q5)18hsIRrZ)ZRNE9NV66P3oD6nZFO(Tc08hkIx8C8tWFSjEn8F)NrLXzF)BJFn)1Q01vxSiF9eCJEllpobdOh3MMv)hBM)OwywvGwm)HF))8)6p(9FBjguZFyvAscI2Eu1c9y43((3QxH((3yp7YL5LOxqLF)BjOLXBZQ)(3(h)p(3((3Gh)9V10)TPxIXw1LjLBttUKGTfX1xgxKvDzCsCrD6lOlGFDbaYSjFcqrz8MQmGOtG)ohJY0QV)T4KK8n)DWF8m6TQl((3(9464FtdPm(F)p(laiRQRlQ(TlV8P06vBFet9xk10jambko(2hF8MB)Y1jlx(Ray)J1f5L1aA(x2gxMKgVrIfaDOIXfEefd4llTQUcqiAtnQetYVUknd)2TlxEbUjra(wFX2IlG5NY8LWlN)q8I608nvZweNLfr)regqFcp7od3RpLUCMci(()kRJNp7YxIltJFmdr7YlrRttwM(0Q6OhtRrrPvrVcJJveI5tfBlrZU6tVeNTfnB84XNrbZfW8af0pVj)1n7i4R9zBlMmQoodgxxuadS468Y3IssRwKwKLUbDbAdg9jJgpUTvPRJZIwUT8T2xcSShZJkYt3ud8VTLLqd)6SkuDD6MNQUGqRRt3eTOi6XS88KOLql(BVnz34ZgeOozID6RLvuMwW4cjicFa)Gs0640nv6an86i2RfPChKoM7ZED6AqE4fusu1kG)22IZS2FhD2NjmwBQwLUepOa(4ROY23sg8Pj5zr5lJGvR5lsRFJimmUoDn6CQqgBOp5(owt1kqGlI(AabpvVAsWSxEyWXHjm1t8TWelNq(hqGJUSod0JSiUc3EGQgH2GkF6TlYYLHc9fr8ThZ91ceoHzD8Ch4aaRModk)FE2vU6RWAUORmdQVo76WG11yHTX61WCNv0yxedMkCrhqR3Ua3s4FSPQVionjcBGpbbMgsRRIa7rnaPipptsH)zJ7qxgciS01R3Ub5unkxBPwva9PWYSt2poz)4dQEWt2p6hFZI9JZozajmy9bXaYiTKW9D9Jz)aBVau0bKSwOZAf9DFCxJ4E1Tf62osBxlj9E6YQfa7lb(d53MSTmg3R7)Ipe3hv2A4QEWc)UfKAXYOpOJC)gfRYFfq2tJCo)Es4l8PGEj8j55C8)ZwGrSG4qkoIkeDIX1ZMoIenkYZJa9Ja9bCkRXBP957jCA8pEpbdXytkmFuIEclnsMV)eW9lYIbdsOS8x7yvABC0kuCw9kcDm(m6pyYvn)QefNGNLah5ZF6Pm0fjOLOnvPVGQgrcKxe9bOrLXpHilvUAkDgvlkValSoeJS7UJq2MOkHHjiBwvb7hAFPlkpPQoFd6tBRqG46YONwKaBZYaxNRddjV2h6KUmJW48Mu76ZXKAFmU85QNtnk628(i86MbKUOsdnq3lba9bRDzkkdlnTa0ow(Me7gtPu0sAMlmiQJrQPysKngikQlFJ9RxJbh8IWn0f8f09iUBDoOtHh8gxGJ28fRIlFsEjbz1j(51xWC3NbCS2TYYTf1SFxvGaUk4b8tEiQuTYhaF2J5vvydxKwLcSg8VdgDW4kdBxbVUOmNgrEJACKB8i22TKFUxcApvc(vyusc2Rb8g6ORbnKE4fSxgJktrG4yjIx6S7PrfPlEM4sTv4We4JQb3bIR1qSutBFDARkz(27c6Onydkgzb1WgMIYlW6VzGN2bxGvEWRcUDShvSnlBh9pbE72cShFRFdhqlIqv(26Q0e0DtufRyMzOSvkj05fxbzEIlAzfCtCS5soI0Rz04T15rX11XlEwddZ64zNY4FIgY3fbSopFtllTzK21yYODK(qgosL8eigvUlJj1GtQERXRZFbwHTRrMBIls(vWU)Qda9o(mgLW6nbpefvryNzNnvZqYfTAZSts8ABRt8ZOtJfyC)4nQosYMAZVlwuFVvd09W2QzNRmrvIuHQVwJgl7sGp0GrhN8Nmu8JkCkH3WANHnNMyDcwz1FmPuEno0bNgvrSDGDpwgESwfANXPrJS)n6WGQAkchCrI4UZrFz8lyHAQxE2vCsqZytictNClegX(bDrdtJoBv8JOvPBWHyRXcpSogTg2hMSg)DSF)AAn0J7CoyeC56mrFUWwgyQd2wvdCxeDlGmAIZpSHMQws2ND(2ksEDOS6qYQdbzynArGTNKu09ZUYqsvU2(ee)8Zodbn92DgaDdHaRRa9W1jZU5ZtNo5amj(ygq3RI3Ka8l8IyW2HglTdmsrzB3GQav(pTs3sF2KfFRASrjWu7my1i)ZVFHHMO1iy1K9YlSwJk)eiLSFlQgSu0QplbknKLcLFc47Ibwmu(oRDsrNeVk)TrC5eH3ipnQVrIDPjfjod3AVJfS7O9()Zc27oTtp6NwCZzonVmuZlkQo4SbzAdx7whVjMOZs)cYf5v1NR0v8tpaAu2pn5U0zJ1(s5yOnjyf2J9ycChNO(D3P1hSwmGtIpoz(ntllR)5qnpWE(0Y8fBRA84Y)5e6teR(actHR0OiBbyhxCdP)frgml(nY(71VqKLa)DAXI5nc9ry)jGScJNEDO80XN1lFwWsNuIKi77tbrOxR1edIKcycwtbCqyscxJdNnwDzZxNn2YcNZVAshjAq9lxoAXpMYUeEeXBIj6ByNnSZVA6KV26ypTn8Q9WLUdvHhxnI5IMwKf)QijrEImfX1mteePjgOhYM65QWisP9yHTE)SppTrsf0zerWSoLAsZMsA1mU2sR9hQqk)womvKo6F(nSy3LHEbrCaeOidn92MKnbUaGJC2Xshzz8ZOHE5C78kaB5jw4r9EM1gu2Zz2dfNnVEfofgKEkeO1243mYetK5cuzBfJ470IobSzthjZI1XH)8GZfO2GLydlEdm5ffdI6ZWwt(OZvU6ZJSR7KB)Zk6IhD49xyWN0WkU)XFotDwP1GKR9CVtND3ZKMihzEECN5zX7VMX8p4ZI0LEbQtFpe05cBNZZBWjpPBwMjU9KaMPC4pNnP)GMPW1M8WEGq8FmQ3)3d8crdO1cdf6HoiT70jF50jF5yfeTGzVNo5l9JVD6KV8t3jFrS5kA3n7gXjxco5sWjxco5sWpjM2o5sq)4BNCj4Klbhmxcs3a0XlX9jRYSQmOfcSIuHIpYWl9VbCiSKelz6DPeol)1i8dhrEtXcy1HM3(3F10PxEZn3(Rtg90IeUs(SJ7D)SBMQ3SkFIbWalQHI1LHaHfWnjjq4HCZQ2GgXyUAgbow17gxu56q8onrFAeF0NCMEoqHjvmVhLlo2Nt3eudZHfoSWXJ9JDaPRKErlqFfAHVS5TIkYtNjFqonFWjf745shQQa6xZQVa7MphFXwjBNhmZ99uUfW5YSxJe6bXCqphMk0XqDWl3tEPw6kDWoOLdn159bRC4ObnN7dnRQmDJ3f56KuYPL3(ICjLjECWjTU4x0wSUdkP6shY7nDYiz2y8(GrQzULEsiDaippiKQdEnN8Xb5GpQGjdN0rkOTFqhv55INUfM0IYbBuPFUojJwpiJkqZ0jxuXQNWbx01G5hIdQOYGWUlc2OF)oyIkiK)Ki2ms60dqZUSEhUDDW(u5E(DqeviX2tE4WsF95GhAxjQOctvh0AGNWjxsbKjO15qZs)B86s43NaOTc(3iL214YAJ(gYdNms3tBMkuGriU1aKv4N9rBUVTFUE1OB1M9JM12TYgS5k5T4Ok7EwbM1HQG9rYD(cvomAC7LAIQKm)5g19jJuYDdnUkOWYd(evjiZGuPyZos61qq1Ts1t2zyoj6nAvCz0dmZldz7qKk6eHQbnRhdnM6gDNcnlctbVnCN2hz0r4NKvkvT3H9XdfF8LLz)vaIdD7yJk84gATJn8lWJmQnPWhAQJTS4fyTxcvAQHQfJscu7gyHdZgsBaA3yahcQ1X)VD12d(oqFh7VJbb)OQ4LOjkaOcpxo7ogdCfEtf4EkvsUnLi0BypNLbX2cn67qLGctnEYWngFCBzLQpHU8WKnpHs3a2qxaVexREbdfRZaLiW6t1kdGED8wzVW5MAzUBqqBeUPk9Nf)2MdltRpKTpTrNW4wNEi8s2Jz(wqFuRNfeg6ICy5XcDxwm7mTYnu57gpP5C)ufD7gqk)OVIIBlR(SAWm1Pw)ZwjYQcS1jw7TQcxfW(aHQxtlqewbxpipJOPqZKrx82BzocbFTJL1gawUTejjoVtZl00p8kgXoqEstlPBVI8iqaQ1Prwt7gIch9csZPPUWlzPXAh1gkXxlwfdETLhlTuhbIZRMMYmuWcTCqTVMjFqUSG6YCaB1eo9b6bQE2NQaw4wxduxSfPXXgv72M6i(x1KMLRUaRc0SkBg)8FqrY7R60Z3CGmnxOU0xGbtuCww(RK1kHY16NCLDwRLvZJ0oAgPoucleibLKerqlfS0znBsOoF7IvsH892Pe38vcGhdFyh)bLVyi04JEjQa8VI8i74L4wY)92xqBcp5aC4LAhLhsA2wSkQxeVzbcMQGo)j8)jIlwY4Oyisn)IvQz7gsPiqjh6JahMQj8unwF8LyAJJ8rLwSjnyh18t99c1LiCiARp6y1OqyaywkRL70rjt6PSkOUf(ZOfWgeqTR9XukOVcRJH(gU4QHYwgrFVlqh)yEwk4BFrEAfnswkaN(km0jVsSh8(hgaAbcg5hoBnAjHxUWlRHIMeojToU8zCfdHRWXxtZs6ClSzEMqETkUHwVoTQsXNxvixVkVCtLj4rgc0M4PWaBrsdFR5bI5QIIcugykQ9zKq8jb)cmOjjOUVPjVdeN3ZeMlaH(K6Cba4tQN9kkSuFM4dYwpsRzVJKBWJPdE60fOiZXd9DmX6kuOXON((MIDXLmFat2U0ksJPDVTz9pb8MvFiL2OGtfVr1keahqs5fxksA5Hj98sYfhUe1lYAooPSxaNdwY7fNB6tA8fGataEisOVaChIu7BBO(dys(fgoh309lG6p6j(xGy)WwcaMvJlQYUxfdGaW)OvwaEToFm)YAJtWVBrMXefyF7XdCmASqeVNrRjyY6Oe3glu1XlcowfBocXYPFITbqddyuDSsRdv8DSGKJtKESTy5DpMpwiUbl6pwWXEfhiFwQLUVreIcA6r9yw7XtPZ1H2(jF)9qV21fZuj7zjshhf2PyXI7e8uX56UqnviiAHyOastxsBbEFuAKYy3(rCKJ8fCKkjzpZ8Y3YCCN1qQRI6j8J1ToNMdcxZf5x)M(CZVStTKZS3syRNpIllbvQte52juYT0wOKx)MoX3gEK5tn8t87CtN7t1uecwpQUIgIr8HZ3tp9Q7G7SPN0XH27Y3h3jp6(pgISwaiDyCy8W4H4X3LWpw(aEqC6BW8Y7a6wxRVJZ8ju(T4JpinAa25d3NivbGke8ObbI8X(FqaOpPJZ)umU3zZjGCmoSJXJ(NsvbkKYN2)uqUV8)WO40blLKhp627uuIxPnGuOM8u6prRxxNP9rBmKTKM5pwf1Ej1jpsHP)ysqRgPpwtPP)aM5c9r5tZQKy2X7J0QiR895Z1QanCW(WTko3oeFcxfGiBb0H4J5QaEoeFwxTYA(HiLQ(p8EF)uVkqk)O9rFvG4)H5Z)ApmgU3FsyfWzHbnANXjCtK)5Go3j9uZvWK)4obBkrJy(GJROpgXmxp9C(hQONBKgpfhDDXrVFtPU5C2P79kI6MNH)OgBD7u8Hpk7M2oYrjE7Mq(5hPiVBb)VtXGpyk6qhnEle0rjU8wfroSrOVFsNbG(Hjw9wjZbiQ9wG)bp(92wo8EgjFl01qetFlGVVr33N1rP9no)ZFaavfGN5)51tV(ZxD90BNo9M5pGD0VA(Fn)bSEt4))NxH)b7wWD()08hOuh8)5IJ)8hwuc4Omng(lcjRlw5ZRbCzaATAP9hu3yaunQx9hs3kbjbTdZFWwW47qR2wXtdsb2Shr2mGy2Jhw3zDy9N3Dxae)GgUEmX9z78C1WUpOSY5pWTppSmElNGdXyY8xCtMkbA)isPD4gtSFXoXkDOG4w8XEXGs4AIdpMg)vJRAfd2G64UJ2O4HOuKQWI4xvJsebDLyuE10qu6iTbEpc)obhMutQtBebfwd8obKeDLM5cHgtDUv7KxrdwpprJrQjTQ44Sha29mC7eukR(TL1jfCCF0hfuG2jy)o7CzkyThk9osM8mzwQSQU2PHU4YQr6wj86ey9l2PwQDodXnVdZYpxKE)IpCetXoVdjn)we4Mw)BGzOjG6cru)ahsDVJPoX3MP2zC2P7D(fXCohW6coVet(AtkJAcOnpvThrKEacMEx00jeUj3djb2(as1TbspKiPtOyJ6l1zBr0oINhRjcAmPJu5WgjiW5ZbCAWoHte6u2NtVDWK3BJJ7LHkHU)Sx2Ap83aQC5xyYeVSyFTSlQ28Qthx(iCVPQCDkji0HOR9Dy2XnPRUNb1BTu9o6lXr)1HGsu2wGlIHZxEr65gh2veDftVqtNmNmWVYoWz6d95cxLx2199sMSmbNJdC4sMAnzGWK7dmY)4DpTQmSWuTjJehmT3hHBTvLRTvysaF5MHJXdEmBYIvZDANG18b7QN0XL5Aa3MRmoRpxGL6UoxL4gETldYiLCLUY7hb5Y(uEDGd7vS5uXB4vp9))gh7XW)79vFrOCClu2Rr3vblhB1yGriTddxt71G7k3tJQUd81i7otAwcEf3o)Ujzh2RswmJ9wtbu5WU2Mlqj(SQuCf4TM2tuW0SqgBN)aF(EXIHyCfOvkVHRj7iDxGPAaB3fu7onZXgVHA73vuB43rT6VKA33BPwc7ketqhTBSwt(cB)Ufvsy202S0liyCk(WCL2E4VtB15K1TYHztZ4xJ86(Cl2(X)ASDVf2CAK9w5TFA1EAsOxWTbrko2bj1H)2qU7iMqEeOTAwyEmLO25AsFQus4atPkBcKuCgcBWZNQ2rxz7q2nRDcGplG8vSGD8RGEdL8aXnm7eWVCNpOYz5V0nk4k6g6CUq2HybuZEkFpEevB6HQDMV2F5UEjQOkwONuRDLtwbcOPEdgmCBprRs4omXuRfWtqvWdMqL3Sshv1v4okAD8RaEWG30Ewel3fRiOp1Vdg1gZtkxD74jITx)oHuapecZy(mKkChvVFDvapeWBYDDAv54cOKbdxb8qaPjp11TUHjRfub8qT(iB4HwjQ6m706GiUyZ1mI8UOZ7zvNRZsudnTuO8GTsCbx25Hv356mx1oZLwyG0ouvLSZcppKkp)av656SLg08QBM3Gx756S12olh)C)P0(nn7tXNRZ6CFcxHvCiXeudab0Kt6zoPN5KEMt6zo06ze3xTnnnNQd5t1HC2P6q(uDi)bRoKnguqB70(ufjFQIKpvrYNQi5tvKC(GvBVQ86tvKS8(o(zVIKDUeGDX)yxxrnE0TmEBM2nKy0Gn)sev3lK8BW2MtEjgap8qYFX6ZlrRttivqdDlQGHTU9(n)HcWnyYi(L4STWVh3vVhIcKmflTpeF38uhdgOQXNd1K468Y3WHKFrAb4Th6cg5HZbDtRiP5D52Y3AFP(Tu3TlsmbVgx0HfW2wZZbPlSV6VHZS(zdcyj5u3cK6I9uArdFGlSinz7xdSHxhXETiT7I4XZaSxNUg0J)cSOIeTS2wCM1(7OZ(mNXAdj5Lup3Ffv2(wYOpnjpdNzLLKWAu)grEymwXZ5uHn2yFcxvpxTce8OvZve2ZM6vtcNbZdeoEmLTEIZfOO5eY)aYC0f3zGcgM)XyD7CbPrek0xeX3Ec)xlu4eO1X1DGemC10BWC2ZZUYvNfw5fDLfyHdfBqa7AIeN5qIAdr2f0MmXjLaTE7cClzfCPjt66niueNMe9420SeeUKSG9VHZpkd0f55zAmlCMHsbZLQw(6cJmcwGVt3ozL5KvMp06kpzLPVColwzo7KzMFCnZOp7F331pM9eS9dqLhMO1cEwZOV7J7sf3lYTq32rA7skP3ZwD1wwXsVgNzuC3U)l(qDFu5RHRcISaWTOulAg9bDO75WyvBvpCs(B4Ne6L8xZPAkWemh4xfcDzc1AO56b8nfxFDP8PhG3rsihQ8tV)P8lGeuBASAphMHL06d)h7cDz0mSmzV3mDTKLVP3wjHObNF73b6pviP3k5B1uwV7(Ex4iZ379qstQVnj8ySgOdjF4UUYVfc2TMSIhuMlgOVtg2Z3Ro9MIrWqxUYnIhx5Ii0eORNj3QxI0C9jv3KLc5KQ7IK8mR6g5iMU8sSLP9d3xzdFs2mtip8pUgoYjF)sdTFFfo8kxWwZuV9bK1S3FTJBye1eQlK(E7ywBk9nM0wt8YFuYPVX52BCWIhKe9BFMWsY)nPEvxY)3NVqgdA2)nYRn5eVsfbm0dLEvsaghgM3RWb1Gp7Oduh4fx1yExH87(btJdxb4qKRRJkTeu43hv2xtX7LS0Akh3rvEsEk(u3hkKZpyrI01fxLKZf(7nJJBZQq08Zwkf(feLEn5NXPkNepckzRCG(nj2z8cUIEoyK2FGdBjecWYDkGWx2M27ofYcuMvUURme8XTzspUAgmoqdPS5BsjqxAdvU9XiVOHC58eF4i4Wp(jbMguczGvKhbwstsr3p7kdjH8A7ZRcFWI2nqNzPbDY31gHggm1zrjdyrRI3KaZryfBy70I6nCCFA1OMq31GNi3UZgUMVpudehSZ7xl3uEMSUYex))AVRMDBByyWpl5Ir8kWws7sbgqYooS77EZYAtbcwwBWq7k6qWE2NK8FuYKIwoYjXU8wrQJfdP4pIKFuyBxlANG37TPY65B9OWVFKuJJwBuGx9UApyE5n75cfQd)AN))wluYFqNQjOTe8AcOoMWGJYktZs7VsrznzlpsRlEdF1zEJvCgyv1SEwm5cpRremXsWu3WcW1h1rF3V)xREyL1OCZMwHJZTQVBX4Xkw2BihGHrYjaN5ETH7m256hUtBRFCdKU73dueMndnIXYLq3Do6U0PqOD)t9CxeKZVXAtAGGKuzFIDRgz4uG(H0C2h1r7QsYD2Fz21UD1RMCZGR8M3QofRSZ6qF8Wt4zZkg4A(NKLotPGG45JjWroJwJElD2paJgtt6mkCdHPuBJTwkLQOI)QeIMUDA046ABFEXyp6BxmnTIijSPdAvd9hNZXS(mtqkPepzLRXlMojvrpwpe0wAXCui1QZr5iRB3U6fhQY8rUef85OOjZZqqsM8HaA7qt7(5H3oFX1tk3nRm3S0S2yweDeQoMej1aXDT9d3rRWjFIzeDT(SXlk5SjXzQvef1(rWbuHJKx9rTx0771COI(oIXtLJPAm(7TZ(f1ibXDwIeG4cBx5IjjUCEmg)1XI3GndKDl)sFHPm96e)wDbN3VMz8KJr4iXsQ5gz2RQfA5kLzS8WgWKQEgEVN7s16YTsxDCjkqjfXCRpYryNqlQ1Iekj98lZfpDTGw)7THYzQSsEyrXFakwGCEYIBQ32hm4PIjSmI4lFhau6fI8JjEuFAybj)myTiUyDlGFLeXW31A7ulShUAAcksE0hdkeXAdsQHGSpbzFEsZy4mybzFTLZji7ByISVuS5QzLPE6GnIuCd2juKCURjrqW)RuIGqIGqIGOJ9dkrq0woNebHebrNhbXmQA3V5bfn(h3R1Tq82u2JhLVQ8EekJMm8Gn)vXg1B5YBKHQsUV9XxwQ)WeZ)z3TkfjK)77MozYhU6Qp(P0e9vuAvlfxXINV4Qj4EIH1gr)YwwqXOfjXszVOojwFiq2771zcaaPOiDBxoQL1bu0)ksQCacctkwcmNy8v409(gObiQygjekRfARFAnzKv(7cGc4GbK5Bz(czGEPoDabCI)K(67wrZ7GBVIE882zNtIGHd)t0tmXiID)WaNA4V)GWGA4VE)dH9Hf29zUhZodXUFdgV7NTy3NzAV3dGUpZKt4mh5(K3ABDfq(8oz7P8yJBM0zHoem8tpadqSFAh7xqy4NZhBEOnhbm8t5X4yJHFkaXEcXWphCEYwROJHFsm3ejm8ZoBcY0lJpg(NYb30ArpEWy4NSfThQy4NBmjCAXWpL51(jg(PcMVNHHF6ZmCKC9dqZphKohbuqmkrG1LjHc(30UdXs8LCoaI3YFNXBRZbGZEu5YaxUmWdHOkdvL986YLbEB3MUtUmWLld8DdXldCXDdH7guZ(DMrE0WXQS3x4UbZS)jKMe3nnDTdBBQ4UrC3mmD3qMfyXXJ44P50K44PPRDyBtfhpIJNbPJhDEuEwVY38TVU(NB2U5FFF8xE83Rv(Esn)7B(p]]
)
spec:RegisterPack(
    "Balance (wowsims.com)",
    20261204000,
    [[Hekili:DNv3ooQnu4NL5MuO7ic5ND7SJMmsD1QQUvTRQA2ElehWeSIXKABMSPkkp79ydjXqacKD2B6nJiMZ57C48lFmEJ8(I38qKe795XUJF3OXUtDDD9Ml3Tb7nFdkynAfCbdLa)9dikIfGpSWAB6wbjr4eKMyReBhnffQGAzgHk)eZBzTOk2Gd8M)X)6V)0hFCzoyEZJjHH4CnWIGMSYJhwiJHdloByukh)cMFyriocLrLhw8Z)5VFybC8HfNriJmuztXWqEgjCyHnhwOJWbGIAFpanhXeuWHdHRtvMIioSafgMY(b4I14DcNdl(isIESgxW6p(0xaqILYnIhhoCfrgNTu51dRiQnGj4POPlxoz6dJdJIEVde(4Prekejqbsskt4SHJbLxIKZq)tgssc8b9tUNenR4y3b6Nh9X(eMeZKh(Tl0(nZgMKMYwtyN0)ULzrroMN6KTzG1D5WfNsdjSv(q04fmD)f2WUEJeJrHjiHeZf(bXi(k89zcSFAuK)QGWzJQxRaeL6NFdFkriVxvJnJdy5tX7Oeg2hs4m)TCKm2xULeGvpb5A4CuoFLGoRzPBzVAM51hOBjp(Dm7bqVeXxlauuWc5pQmopioO4hBcKpntGLsarHZrP9ZVRjq5NiKPSkz9UHSH6naU6rAtQ6KBf)ZiuJjwIeXkOKQ6wPtauhdYBkreMJOff26qjNNTrEPZ0mcyAgdlGQMvXYgAnaP2IrRbXe(igIU7FX8MfneNKYGYjEw1OEjZUtDdvvP)sm4vnljHXW8xGXFQNdllRiLN6ZXjict4NhElD2ZZM8GR9alReWzHMXvy2poY11(n6FttTFsFrc6R27ZLbsl(00NM6oOm6ppXDVPaJCTTlvPwFFxCgNtcqqvdCSqnBfYr5zaX11MJJ4yrSVQvkIWXqipesTcm4dITiEY1HqagtR6wyAVpoGs2OIUqWMVLaxPhdCEssRZjMvAAwxNY1kKQ6PYEqBrSZHtDbGEmJAHfSru9upAY4jWcC1WgfAVG9XmCcbRkdS7MfunZM2OkoV92GX6c)PCD6tJMEJoyfKNnfMZwKvow1KNq2hIpnwwFA2g7ZYAwuvw(s3b0X2mZELYZzhVZ9rPbzIzJnM)ijjq5qQFib)0SXoVThWwSYrdCWUak(u9XO7Hwz)YNn104wxA9NFyq1qZXSYm3(80QhqD(NVQUwPSqTUxNA0pnoOWWJ6xF0tt6Rbp2FRTZDTyiR7SQVSTXcuyID9QaJ7VLwGRi7PGEH46hl9wuyrWERgDtdVP7nz9UXSvVZCtvNtB1wPyDNerH3rZPqphmdTKId3R9OJhQFaSQxYbLKemsW6NhzV)4J7rR6G)koit9ck3IVxSsXBom6uaAwHENA7OqXcSTbTW9)SM1zHJ79HJeFm0ZBEaNaVPfb5nV7TrQ1rEsWP6d8xSjsHWK(GqxwcPaD63aOTS)P3lGACde4KsflCn542YtM0zmD6MP10wAXKqJjA9IUtn8DAlrEKrJP9UoBIk8GQlPA8o2Q435K8zIo9ZMxYqsz232dZEM)t)T8fCNug)DngufXMMOmJiLM)uhD765C1o2p0rSnzJP079DuVl4NPuEKBh12KYMwXQ9wn6UvyXPvUPwPte5knk5vMqxhy0DjLoTB3u3yvkw5Rs8Z)QJTUmrHAtZvBf1R(wNAOR2M1jO70208zTN(at))CABltLQ8fdRBuA5D01thUJPKw5kx380xhuBAq53eQYUwHvtj1T8wva5KZE(rldJOvV(QYcTuRL7hMw9MOQ0gxL(twPxSv6jDLBMVYnry5MySuxFQ5UIMyI8ntfPvUixRcRPz8gZsBVVPL5RLgR0XXoxTOVWLU2sMw7rB4l6uEwEPy14Rn5px6sFTe9K5l(gkQq(zunRq67x6PTxdVuS47NB10x5rNLG8ektgNY9M)R41ek5WcRFP4)xN(2E)h]]
)
spec:RegisterPack(
    "Guardian (wowsims.com)",
    20261204003,
    [[Hekili:S3ZAZnooY9BrFHr6M5SL8RDNTgnvLlxDP2u52k15nFvCOfPSymfPcjLv8uQ8V904bjbaXtkkz7B5E1TRfjy3n6Ur3nA0ayXSf)(I7ddkJw8Bxn9Q7MD10BMo96f3x(Y2Of3Vny5tbpc)rAWg4F)VVlipmoi91VpEF2(I4nfxSmBZeu7EjjliebRh2fNu(RPlEqkyl2gTCX9)1)X)9V(x)LhPqBX9RJddJiFsuXsL45xE97LRJE970ND5QS8ONJYF97HrRc2Lu(63)x)V(pF97WJF97mGyx8Li0wCzy(U4WlxfLhK8quq(LbBtkUmimyBz8Zrxa)6caSjt(mGM8G0IeG8dH)odH24Ix)Eqyyw6)c8hpf9sXfV(9)AqzWViHCg)3)1FhaY6YYTf)YLx(yC56DpG6bxk00jambQo4MhE46B(5RcxT6liWgTkkTaijatzRaYf(V)LG8NkEkg6obPanLdcL)8QDPHic8VLhL(Jy0F9pIEmkf6ELXzPeqd8RyGIwMLUk(XD5OgTokiPCn6v5rfRZscrDL)TKGII4LqlrSm4X7XFBbWTxUdri7xhbV4LSD5nqaXt2LMhbSWhsIaO8RB2MLxcp9VH4XcspGGkOcWLisljUOSaytrPLrycB)64e4LpSB1QlGw4dmPnxSB7fG6vE2k4DlUpyjQRvmFzqsIp5h(i48zK(j80YphVAUiaE9)G(zFA(Lb)V7aUZs8RqTDmqzpeuoFQhw5a)C)yGIslN4nshKqAq9ayQE8XbLvuva)CgnGphgxSnj4f)hIsY2pViQSmo9XIlK2yFIqftgJhr(XfpLMTp9q1VQe0t8kZE8rqGhwRO6Hhu5tEqKhs98IKSVnF2upmzlfLxecqVh6y3ElMQvruC9YTGoFbmo4ijlchPOmln6Z7kI8HHP(pUmC(mv8CMpOp50wqMa693MHzBwtPnFZzKyFGAItfHv9((KKiQbvq2gjVClpRIJsqArlZaR6ViWOrekbR4MzInWzxHqFvpctG0EW284nb5Vq)1(G0YcFudns)LcqVUHmaNao4nMgEIB9Y1b5pkoqapKe98s4JlqIqkSrg0YZ3TTK(BW3mWsbhUpAwdPyTnWD0dzffEJOTkg4lOF7k2GEvssu6JObd5zb5AnYi2yVWicSfEUnQypMNTprPouswg8gsFRcl4VWgqVkikpoc0dZJyvlBEQ)24LpTBRbWqv09rHqa(CBtQehzFBATjy22Ba4rPi3hk7)LbPp5NTfzUMcDYh4ypVn0oqF02Djjhi)jWx3TfGF0Mxatje1PSDLfXHr3oPTcf1PcHNsibVXJi0WfBXYiIDkC72Yi0OYrgI0gPzWUYm)GYsiiDjSlTDNdT6(tKq9gW)MmuyLugAv)SXyfUV6v98AyqECBQJJwAZBPSOkCsSwnEt2ZWqRdv6BtmqX7bx8RpbK74rucH(1y8GTp5xgd(hMkPhzYyhNFaEB(JeCla6zuWVROmionIe7ObmegTjd(O4FWzHBCTd3naKqqZVvdPSGARG4hoXt2tRKBTGHnk4YJ(drLSU99e86x97Tll)QDr92NbSw5oqRhXkJiEccwQ7fqzkAde1VKHbJ2IySWeZYH)BJlVXcY)dn6RtmnOOoWlvmwEgPqCyscHQLaz8yXoMaF4a937HPkhNE7eofSitDa1rJBxpQDW5EJfJK0csqzK22tfTc82zcHv)Rr)WySzM8jNSlnQac49X1YGf1QhBR4TBkvV0ZvTctDDrx8uYI1RkHQK4UnpczUR4Rit1uIM4zfyIv2R7z6TT93vzl3vm)QJ1o84rW)tPDxMEADxf9cuhL4hTd9udD1KGLiBOrC9WrnMusIatTXB2a6puBEeNBinj1Xcub1MUeOscSR)pWGZiQIgibpq)7aymKFrWQOjTaqbssp)wk)CnAYCOVSYJ2UCSzmkCcFbnPdrqarlzYoBuoy2wwOAmD5h2LxykczJHFtfQrXPWxVeEB56ittm0iq1kUYJwHYMOvyAtWoXP3WQwqdVctg(O2AaCyFNa3lUmI1yeZJRSfnUoMpSGG(yASuKhvhjfwySmdg4Tu2evpOYeHRJCQM1btS5Tr3HEKYFRhRYKLbBgNzlXIv8Otl2gf2ITipQ0pWbhlsWJ7aSyF82imBJfa4hInyjrqoUEgl1CsYCjfFAyCbIjgoHDQNcdfoi5fs(o0Gp(pa)KQwsMgl(rGYxDi00M20hVyzwr5NyHa6bDtpCSuMGNCrTgp5opm1IrPM6qcsDvc0XYvBR5VsFnv7bNieKeKBGjmm7GCGkNB2w9RdreCu(a0O6Q2((YSSeK1fUxrdn4BZUazRvTVbk79p3snTwHM9JikWEJvOFvR4HaJFqss2E8alxzI9HwNboTglbEs7CEY6zhrAQirIJ(QqZjAXaMEoipgr6KKY)S)M4qSBjC)YpUWFFwE5A86m(5T7YJas45GKDrGc3y5j(5Gi6q5bmbeDahlkmOml)fFGFTmElm3TOlIsjCoqsx1kmFD1U8xQFjki7myAEqu9fxSCxEo0q2H1iADdky8T(pKKLf6JtgXlG67OEbQyfxnqQMvKhVLYfOoXrpOAaLeqdV2N(AEk3aPJ4(0xhVzBom4i0VaI)lSUfJ0(9g(yBey02uSoEvjzs47JYRFlUZhhMLa6U(Gwz2Y4YxWkdJrP37teLmAxFcZC6lwdkCKqJ8rldq56joZEzHbdhgZuh4BUPwob)pGchzyDc4IJMaeuimitmp(IGtweuiVWNT9iUVuGWOmlJNBahayL8XGH3NMpZ03YnMZFMAq9T5x5gSUcPSnwUfMB1Ig9QyGOWeDaTE3sulH)rNP(TbXH(OApkmcfYtzbmdYAGSfImqWG)ifHzzYmkBmxy6CjAvsg8Fm4)49QDWb)hDJVPX)XObhiUbR3joq8KscFT57O(pq(ladDajlf60wrE373XiMhDRHU1J06XscVNmSQEI4cVfLFp0x91F2gI79kB1DtpiLFZks1yX7DAp3UEX6S9OLX0ZO8Dq5ZDrqNu(yJCgfk6CXIGwDzhZ9DIfLI9Fwv8VU9v2u7V19CJf18XwPOouIiDPJqkI5ETgMfjd1LjHBfT8rYjLrwX9wrk3ZeN1fLmsfV)idjfvt7Xuk2ce(MkgzcMWTs74Bcn4sThRBCp)eHLvRXTg2GFTQsPY1AlUTKLumX9tTe3QNlP4H7LAhwerkkwycK1xRWT4381pdvnPvTbl(zMkCaT1cSiWuv8VTwkak0iT3qp5drT(k2h0VQj6iF7QTxr8XwmV9BXX2M3zxT8ksH1fVB)sEDP2DD1yCyWgnQ1YnfZuvMYkEq9v7Qe)sw4trBHuAxfmAQokDY7V1yTvSaMrmR3fDfkjV)btwAO6qUxYHsTDmIX4bo6Fcr3A5MBzso4zK6goqe9MKWqvZYyxvjbyv06cZbRntTvwxSkRJtr5JX114wxmdTwS3w1tk(fusGztlDSeXk8CUY2v0uwzUKGFmSrgp8bB4HXrFD(mf5x)k9SFwU)bf5p7MdkaDfHadbatELHZV(UPtN0dIOhsa6CDqAiWEqJVaRYsQV4Jdh6R4yQOqwbhZXYAS8xP7YUr5owASTws1QsDH2Ap4dOi)Ogq0BR0M8K92QH0mH)bKnZNpihzZ02jKtj0a0x8yYKnRRtsU685)KQeBBmjzDodEMZr3FWsr3bPIh5IfZCMb5sFjxAzPGXHIQTq4HnbPbCvclpLYwnSnFAvffEKgqok70MSiJSTsyqrPHiZXJTqEDGrZ(2BLgDungqR0kAfxRKcRk)yAehyh0ISCMJIazRimMhWuUk4iTpWKskYFH1WscEbpNw5dZOlQ6bPyr90lElMgaOkiVIGnYcvv3)g0Ur6EeAcRzBZAsl3e0efkCCycgXammqMGwM5rJBpO4BZhRzyXNMnPHevylLzzYqpMWU4Eeo0GjYByJdPpnB6KVvpZwsByTHHQEcAb9FWKZHgPysWEEsc)erkIPzQiiCtuqp4A1GPipWvxHg26xNF30kftWIGpgZYmzjinfSzPCOKuNjeLu2zhOQojK)8RPPNkj65iC0CafPOP3iSrBovwaZdEkQNh9wlgbqlkhHh1zbPoOCKcY(Ir2ElhTIpjik2(lv2PXz6jgVK82kfKP(mFQNihvgd9UJUtt8Fk0Rx(c4VYpauCNJCn8oNjm7op9gczMiBldRENEF9hTmcz19dViQTqO2zIPj)EqMpZrcYnp1ITdQfAF9kpPfg4Xl0idSCZE8rOgZKmmJvN9FiJXfpiIBEcoiymePLoDBNemOc3SFRwE77JYJm9epmtbA1WqHVqgKomSTag2waNRCv5m7DyBb0n(2W2c4F62wa8nVL1D1rnmebGr)ddrayDF1gdJdramebqF5jBicGUX3gIayicGElcG4uaVph0H1QLUu91aGwPheDhCVj(hadbP4qxr6MfAnjBVp6HE43SDjmyqYB)tZMo9YRV(MVmXdDW61uVInmRVo)6PY9I6XDcgMg4xrXYsvp341QS1Z9qgHOoOPBb7pbvawtg1AWZbjzoYJnZrgxfSMJIlAcu1u4XOainIFVrCzUYmy1w85yPnwr0ItShoi7Zwn0ZRzEmYivzcMurR88k6Ze5wuMS((ihLiTUjAruKJ9XwGv1Y15yDhOL64sNoRUCnJQnzP)e7tCnhzC4reQVTRbPeRXvlRB3fJM5z6Pys9VeKK8a6ilSnfYJCZelEX9CLe7MyfTOPy5Qe(k6D2rRTxis7pIfDfZvBFT5vL3Fz2ULRf2gE3mfxH(T2xvutsiNrabJGqLFG8OTb5KDNG0HCvOf1LJ(F29meobQjoTznzqljqvwi1EFx0gZldsxgbst4B)m6F5J3njn7npEI5N0sm7sXHqtOgYJYJW(OPcMorlvHICwjfDAc6XmRyVlyopcTR5kp3ivP(Ndiw4817Gmczs3utHiZG)0hStwevhxaIqbRvit7K3CrZLtquYkFY7na5GhYsIlwJSexqoW)BbBYRqah)k(VGD7LApwbYnYouwhwIaAzcwxcbnXzkAtq(tOz4IYi3(4e2GLOYym1rHlU1BIlkIf2NsTbCjmn40cvGd3binXo9a6OJkMw1d43YWemaHhugv)m82iMh8BrqgFeb0XJPGgi8PUDGfWbGAlDD87TzV)x7e9D7HyGZDPt9XzahbPEBl(2DWg0IaJtFpEehWpy595HDGW4rv7026wjyHY(DDRAlhekSZhfckTOWNxhJhkc8ddXn8KC8iiOvCYoOe45lNLJmbou2xhEc8YLoCmkWbaQIBpCGkWb2E4Ovqx)8J3HSaxV5SEClWH535h8cC0671JGHo6IW1JLbo0SvUXd(9SVlzJwnQcrMGLCJSCSG(Du(yLttF6DxMzvsNd5OvvoA7MO1m3tpTF0zRvTK(9CEB1t1NNm4Qks8ZwUCvraF6mMvxn0WBy(DDMQQNTYBdrD2Y5RwvMtF2F7MgRdKq)LhyTKApLryn44SKByDdtERZsSgARVYxSguCmzo2MXyXhBoKFdC54Yq2(ZjJLgWp5UvSKoo1osEBCDC2Dw4IUMdiTFCpCACiC(Db8(YO)jXmFVzy)eAkV2FXClsPtn6Qt9eBs3QBgs9ryDfhtrIK11t39nhhm5wTG(aG1Ml7j4zZI2z)6qE0l5JdlezV2fjUFh3RlmP1eiHlD8Rt5XY9DIGJ7T1T8Sr2wVoM9iXjzrmTMELBDtv0YkxEcCZSgP8wSiuVllWP1iIZsg)NiBbpTgU0iMvS(NJDDbqTgVvRhQjmy5cIAnELT(OknK50cKAnjOy9sP6F6xWuRrI81vS9cOAnaPdCuFZ2tAPIfu1A0OA9vBVWOu8q(aRHViF5dXcUADVt)6V2dlaR1uc76XoUFxNZ28B7wqwRP961NTNj8USaTwt08EI496msWXuZmf5obWTgxHWesHpp(hCwrz3PsGbC4)73QHvBRMklT4hoXt2tRKQTGHBdjuAqzmN9d7G3BXsXOc56ZAr)LHmn4)nkxzotr1bpD(jOZs(Z0QICAZKw30oDa99to10sM9q210a)tEE20nC4TmJBAOR(i3BAaFxZcNnJJI7A(4wCpaQcapl(TRME1DZUA6ntNE9I7rZvTyXVV4(LTWl80FBg6v09J9I)YI75giT43Uz6I7jK)I75S1aWlhOI84Gf3BLtizEHwuceREc42BBia2bG6XVTUHqeW16jGF6wBqLrR5n9cgFilUV2jc8Nv(1qe1nVtiQkxBiA6wZ0uhuvS0LaIaUZEcOA4tVH7FYfC7MAQw)ro5qcrO)SaH2qvn(HyPkh8hHa)xuaEER3ArqxChHq9SPkWnJBilrSE3rU4pctyIgrRimr)qSuND(JWGx0ezf4jozmbur)ryqkA0t34MU4pAbAqd26HkNEdoFgC(m48XoCp48zW5ZGZh3D(iZhtTodtbgWIqIZkzlJVmhgvqRX(P1GsfxO2QN1qsV9671vOanOvARyPbHfFTdR(Qd1tGfM8zDoBK471AjWS7G7j8g2IcOxzLlUNjHZiDCoNFueB2ZrTRsU6a4msPn4wM3dbIvYoBMzai9L9kXlPEb05gsSebA33fnwIdjMKJg2yE4duwN3hP2DiuTl1jGwhjYmiHrH2seOX5HAMGRl)pZaE8Ri1valrRZ9cQMaCa7wwAayukAbUM1jSs(2ysYPQcaJ9B1ZLjGv)c)3qY4NjYsfT2vlgAwjzjk3TQgamS(j9uR215Nnwb(NZtV)SnCevl2FdsQ(npWvn8xbZqsjaWvdaN4IaW6QaahEZu9mo909b7wKFMyWAQNabM8vkJQLUi8Su1rSm69qba0ubaycxveI4vJ)es11R(Vll)pMIvhiAF6oJShhXiuL1sz(Wz9G3N3Q(ycXGHtz429ltF5XMjOUFxFqjTIKZeXWe(La9yWinVRt5ULBCLkcCvzjqLbuQcDpDF9B9f2pMwvzSNSp65J20G1x6LeQcSz1DBeDGV9xUrINnU4jEQmvgsc0RvzRO429NszUC9(lL2uz3Ff3obNJVR68y(mER)R(ET1TJXGolsneOT7aTXOCc0ZxhKgcCEKzeKtmUHZxFTECtforj7sJkahjpUUSYLgppSXbxNofOv3fyrTiXRYxKA9nMRLJnXHKt1A85yamfb2li0pm6oI5zXmlWLHCYp6cK3ZK22QBKe5Nv8TAiPvFKg7QAYv8xRcDL)tBOWD0a5yOFS0B0(1KZhdF53S9gV0j0C7hO)(Iy4ITx4IT)WbPYh5YfZSMbbtFjyABdHX3LQQ6(Wb6n8aZ1WjhTYE)y38TK72IoAArm9V9RPDtgXrMJjCUO0q8f2UfcYdhy05V9wPXSvJcj3R3FGm8RAEqyL)UkuipP1TsRKlU1J6MB9KC1TE8tV5E890gkcuedw5K3I32v2RQR(CdJfqkQeAfpoWM7mh5wYMOs5KdvWamGvcYlaBGCEC7XqFBUU7y)pnBsdrQWOS0RFTdCpdhLXefTSX32NMnDcqpCnI1yy1jwgXLObFfYU3w4U4wejk22PIMQVLHKqs4RukMJ9nH79(w8w8DPJD379Z1zOt5Gn5(MEq84lt5jtNlhnDhZzt3rna)k0a8BuLjd0zEwFpcFe759MGqgEu3LY6aZXkL7bESQmYiYJxXNwOJ9EK3Y4nS8IK)UUWgypi(OUuUrm9(Fq6)ZUZtVzZOwNBGn2H9ohHo0fbKyatVaa1paS5qDXltakUAhFCeGTfrn3vSg8kccmzUGD5kATl3rRhJmf13SuKQkhEhvC0hXWfNU4E)dtO5ijLQunsf2mckxevNV7y5Z2LSST3YYUDnl3LXWQqSgU6efx0Y6UPLFxDvl)gExl7(TAR4LT8WTTS2Bn4UEDlpCFl7UQzVEHlFQUXL7ZRC5(9oxwZLU8)uCRlRp7D3OADXgcwWCVCiyHHGfgcw4e7YBiyHUY5gcwyiyH(nybvR0DCkqpphCmlYnT4hQHeT4ziky4UB8paogs7IUc)nlqDs2EF0d9WVz7symJK3(NMnD6LxF9nFzI3JldzQH1gU5xNF9u5oD94oz0sd8ROyPRib346QfLG7HmIzDGtBnq0l1VhsSA)sK3G9kkHlbwES5VY8IegkC)yjuZ83OClGjgBQEYQIrrtRMCKDRHnLbwPaRVs2xcTrj7gfWIDFH4j3WIHTr7W2OLu3)dBJwvKz8W2O9D22Ov5jpt5WgQDyd1UAyd1oSHAh2qTdBO2pEBOwrhBIBTw1qLFRp60e4A6gBLyqZ0wPTByke7GryQjG99GDjsNuIk3PSdrAle45U6MEIQj742D)JUzTin8d3bVs3NsI8WDORFgf92eLo(4oDyMsk6Qgo13CAYtN8l0ilNPIMjuD0SCzuLTtYYW8wmpjRZp1ZpXlX4yunXlRM01r3zKmRlf6mQpB7CWH1ygd8s5JmMzLmFmvHNi3GO7titvxxLPEPwknpjnvOXWEK201uuR4mKYHRTeHBT85YP(S3GFUCMOilNmNk(HYcbuZ87oz3JsnZiZO6TZxFsgMhOYnON2P(y19SKnZBZ5BvjBNV4xSIB6W1TKH5qELktyQyKFuMejWk()BVJLDJCByFl5sWmhArlsd2)GIEV3ZuNbkyCxNmdKhN0cSOF7vuVSEqsj74GMUq3sgzlskrXxMKcBJ14ohZc8M4yj7(aJVMucvX81C3g72w(EsLoBsTstzQEM)NBnLSkhqPOcs5(O6xJ1LEtI626VFNMDneb0z38sXmWbFfYEQR7j3NuZPrylVVN04ozC6kASFO1B114Q48BAdCLPupDAxI4TBt4cs)(T5h0U5cSwlgfYxd6(tznmOq3)3JESRglzi7IuOwtJTBq02WSl45wpNTlUBXFt7ygw0RfmnTvs9zzYj3rV8Mbg7sFOZzXR83vkMM1HDz(YTcemW)ReCSK(XyZBRMjKSPMvSdmzLHJ1gK4oFS88MG34jMwHeLIostOSK0Y7lBg679NdqubxJsz3hNghiF)2rQHjG49upmaq7g7pwdXJUrhw6UKD2PHUJGcJe7WWZuzd2Au(dCn0gy5M1zYfsMPN7(R5cm7IAd)BFZ(pDQZ5hg7EsSpBggbodiZ1mp5jiCbW760SBlRCxLQ93GhQPZHoDKlTcvNxFAQ)Xj5iVlrpkKkDFPwdFxj9Uw(br)lQz8O6XGsCC9(EDxjF(y3OLcLHfJNE3irASWY99t)AhEUBAGFBImaCWRcWISlayt3XSwCJ3Fm)WojX78wWR3jT)S18xZp5n(vZuC8SsqXrSa044DZLYT4t6Eptd8GlhIQNA7WECPlxzAhaFWYucc2wnsdkEYpRq(xpDmEbmyXF7OGa4AQd9sABFpWISaPFR)IWKVkiGspOrIncpZCo063JIZJY5ToFUugekKKJE(3kCeKxeoZN8g6FY9O2aRO)nfVU3Rj7ZotWrDZf9J7YqzC2(fPkDh6kdrdfGXEOviPOcbfLvlsw6vemmKScev)KFBbVGNmqXEVjV7MiPf6pFm(SIVONZ6UgBTi4ksdFl2AccVoTgiF2MhoKlXS)5FuRlGw9LDD9hYyR9hacFjxNLJG9ZZxctZHUHHZVPpkU4fVTGPSSraPHdGxFVtEXTO0(Tye(7d9k5rVXHjyIRjjUxzGzVNYsjxLnQ)l7hPJT92QmUAsPGciIx7gMead)ckQIAQFPw161QwVTSMZAvR3Ax5yQwVwX69)3I1tRrGYDoCncfl7De9cBAjW3kk8MAMp3clBQzw7kxROW)(updENMDUkOD6ta9h6(vCW1sq40BFmZyFEpQu(qodEZd0GMRs042txL7t)1GDFwxxxUiO4BqbswjpyU9tkPxjzCY3qsB8FB)MWQ4)mwzFf(uum1s)CyGOdQtPYwjOA9V2kGLwbS4i1wbSSSLC0iR2kGLwbSejWLT1c0kLLwPSal7TszPVCcn0kLLwPSuybUvklTszjKkALYY6lLLYhZSITwSClBtJlQJuW034YAGFZCqEZFsVGvm352jP)L9htByF2g9xgtfN3XprERiMHCMuoo)a6gDLcY5HTm(YRla1sVzAYrp(8Xm9gcliA9gbnKXsgFGn)gddP5IkTxeBCbnOQ91YlE8iUo63pPSs7riZuZr0yKWJZusuWVDTQetx32mCVMP3NrwLHXCOmvYbMIY1N0SSqejJwtBqLnPonPonPonPoF4sDsI2dIKMK4R(l)uE82UEE6yCFtmlyawBXa7Jvib8I(IcukU0jnX(CpMyfMa8kf)50RQh18FCWpd8gpQcNaFlUtlXag2gBSaZWtWLVCFnqD6f9NMXawZpjf6i342nWdY1lhfk2mfE4pugGuZXa7)oCQqJ49l3VkwLC2cCee5iedcifqmEUUDWMpS(jWEzSPrWpjrQDhBIrO9mSZuLvUuaj8(bLe4Xi5ngpX61ccHxY8ebowkgE6GzCy6P61LDpEEOF8eiOFmMSZaG5raiOhk(nddLBcOPJs(KuSma7nokb4HrecbV2tGyK9MYo5xHVdlKKHV1pGz5MDVxJK2zx)wp3poQ2W1tpLLxxpDw(YyPjvtmMh1ZKq2sCXo3y51mdehGFdCuMPCv4)nDGkEi(RgN(zgAkEAkEQhNAkEQf2lJnTP4PP457sfpqBbFcG8d)(Vj(A)q))8h7(1ZsLd1st(m9W)(]]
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
