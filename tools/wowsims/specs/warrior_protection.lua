-- tools/wowsims/specs/warrior_protection.lua (wowsims packs plan, Task 6): Protection (wowsims.com)'s wowsims/forever
-- request and translation. Values from wowsims/forever (MIT, https://github.com/wowsims/forever)
-- ui/specs/warrior/protection/presets.ts (ProtectionTalents :32, DefaultOptions :93-102, OtherDefaults :127-142) and spec.ts
-- (default gear: Pre-BiS Balanced, prebis_balanced.gear.json, spec.ts:87 at a4bb3482df) at the pin.
-- Disagreements (P7; floor 0.90): decisions on-GCD 0.904 (94) top [shield_slam -> demoralizing_shout 3; shield_slam ->
-- sunder_armor 3; rend -> shield_slam 1], on the tanked export (central fix 13: the target swings at us, 76 swings;
-- the incoming healing model; Revenge's window read through the aura-only map). Each disagreement once, wowsims ->
-- ours, at the log's time:
-- 1. shield_slam -> sunder_armor / demoralizing_shout / battle_shout (13.53, 19.53, 81.15, 123.15, 165.17, 171.17):
--    wowsims casts Shield Slam the instant its cooldown ends; the decision runs just before, while the client still
--    answers "on cooldown", so the belief pushes the ready time a probe (0.5 s, VirtualState CD_PROBE) out and a filler
--    ready now wins: replay limit (the decision instant at a cooldown's end).
-- 2. shatter_curse -> shield_slam (30.38): the Orc racial at 50% health; the replay does not replay our health, so
--    health.pct reads full: replay limit.
-- 3. rend -> shield_slam (85.65): Rend's condition needs cooldown.shield_slam.remains>=1.5; Shield Slam was cast at
--    81.15 on a 6 s cooldown, so wowsims reads exactly 1.5 and ours reads an ulp under it (the engine's clock sums):
--    replay limit (an exact tie at the GCD's length).
-- Worked: shield_slam -> thunder_clap (18 at 0.585): the state read a `shared = "target"` aura from the player's
-- debuffs, so Thunder Clap's debuff always read down (central GAP AJ fixed the read; the kit shares it on the target); the kit's talent costs (Focused Rage 1 a rank, on the shouts too) priced as wowsims logs them.
-- The replay does not replay the target's swings (replay limit: rage from damage taken reaches the belief only
-- through the truth's after-values); Revenge's window (25288, 5302 since e2842f0a78) is a hidden aura in the replay knobs.
-- Precombat calls no list (fix 16 does not reach this pack). Automatic cooldowns (rule 13): none in the log.
-- Re-pin 4b0030a44b (0.7 warrior lane): talents 05-05050005-150531120300001351 (presets.ts:32, the owner's #841 build), the APL's
-- precombat Bloodrage, Battle Shout, Battle Stance, Retaliation and Defensive Stance (Retaliation sits under the Cooldowns
-- toggle and needs Battle Stance), Heroic Strike at 20 rage, Revenge moved up, Reckless Swings (no talent in this build:
-- the line is never usable). Revenge's window is read by 25288 again (`auras` below).
-- Re-pin e2842f0a78 (Task 14): talents from presets.ts:32 ProtectionTalents (35301003002-03-050530120301011351),
-- hasBsT2 false (DefaultOptions; battle_shout.go:30-36: +30 attack power only), the APL's 5 changed lines (Revenge's
-- window read as 5302 in Bloodrage's condition, mapped by `auras`; "Battle Shout: No Raid Buff" folds to true solo),
-- prebis gear (5 slots; main hand 2.35 s as before). Omitted 23 -> 23 (+1 `dropped the unresolved aura 5302` until
-- the `auras` entry, then gone); the pack's lines are unchanged. No untagged GCD-0 kit cast in the log (melee OtherID
-- 3; Deep Wound 412609, unmapped, not fed). The R29 audit's stale request (it lacked the APL's new variable) is
-- re-exported. Kit and world regen not refreshed (rage from wowsims's own numbers, the
-- 11-02 catch-up ruling).
-- Disagreements (P7; floor 0.93 -> 0.98, decisions on-GCD 0.990 (97 of 98), n 98): shatter_curse -> shield_slam 45.03 (the Orc
-- racial at <= 50% health; the replay does not replay our health: the old class). Nothing else disagrees.
-- Owner L1805 (translator rule 23, replacing L1462's omission): the five lines reading the player's health (Last Stand
-- <= 40%, Shield Wall <= 35%, Stoneform and Shatter Curse <= 50%, Healthstone <= 30%) use configurable health thresholds.
-- The 45.03 disagreement stays (the replay does not replay our health). The normal lines now need a
-- readable client health pair; the hidden-health display lines hand the same thresholds to WoW.
-- Thunder Clap's and Demoralizing Shout's `debuff.X.remains<=6` are wowsims's own refresh lines, kept as wowsims has
-- them (R47, owner 2026-11-05: a refresh in the debuff's last 6 s is a maintenance need, not a filler).
-- Measured after 5049ede22 (the replay's GCD end): 0.990 (98); ready-time real 3, all early (wowsims's queued Shield
-- Block holds the GCD; wowsims.lua M.READY); live 6.0 / 17.2 / 17.2 (was 10.2 / 14.6 at L40 / L60; rage-starved, gap
-- CK; L60 at its limit; the seeds 1-20 sweep behind the limits predates this export).
-- Re-pin ab0f00e4fc -> a4bb3482df (RP-WAR; recipe patch warrior_protection.patch): gear prebis_balanced; the APL
-- casts the trainer ranks (Revenge 11601, Heroic Strike 11567), Sunder Armor after Thunder Clap and as the filler
-- (41db2c3fa6 / 69b290bbf4), and a new `execute` group behind two hidden ON/OFF switches (Execute Swap, Recklessness:
-- settings off). Floors: tests/Forever/wowsims_warrior_spec.lua.
local melee = "&target.within5&!target.outside5"
local contextual = "prot_contextual&prot_attack_target&combat>0"
local targetThreat = "prot_threat_spend"
local packThreat = "(prot_threat_spend|prot_pack_threat_spend)"
local ordinary = "prot_ordinary_pull&!" .. packThreat
local durableSingle = ordinary .. "&prot_single_pull&warrior_sustained_target&!prot_finishing_pull"
-- The selected recovery target has its own positive melee check, including a known matching dungeon plate.
local groupedThreat = "((" .. contextual .. melee .. "&" .. targetThreat .. ")|prot_loose_victim)"
local threatAttacks = "((" .. contextual .. melee .. ")|prot_loose_victim)"
local safeVictoryRush = contextual .. melee .. "&!" .. packThreat
local pvpMelee = "warrior_pvp_target" .. melee
local interruptWindow = "prot_attack_target&combat>0" .. melee .. "&debuff.casting.up&pve_priority_interrupt"
local noMajorDefense = "(!action.last_stand.known|!buff.last_stand.up)&(!action.shield_wall.known|!buff.shield_wall.up)"
local readableHealth = "health.readable"
local healthCue = "(!health.known|!health.readable)"
local charge = "prot_contextual&prot_attack_target&combat=0&prot_charge_range"

local function rageBudget(spell, threat, followup)
    local cost = "action." .. spell .. ".cost"
    local enough = ""
    if followup then
        cost = cost .. "+action." .. followup .. ".cost"
    else
        enough = "prot_bash_reserve=0|"
    end
    if threat then
        local override = "(" .. threat .. "&debuff.casting.down"
        if followup then
            override = override .. "&prot_current_rage>=" .. cost
        end
        enough = enough .. override .. ")|"
    end
    return "(" .. enough .. "prot_current_rage>=" .. cost .. "+prot_bash_reserve)"
end

local function dumpBudget(spell)
    return "prot_current_rage>=action." .. spell .. ".cost+prot_dump_reserve"
end

local slamBudget = "!(action.revenge.known&buff.revenge_usable.up&cooldown.revenge.remains<=0&!"
    .. rageBudget("shield_slam", targetThreat, "revenge")
    .. ")&"
    .. rageBudget("shield_slam", targetThreat)

local block = "toggle.defensives&prot_melee_target&buff.shield_block.down&" .. rageBudget("shield_block")

return {
    class = "WARRIOR",
    pack = "Protection (wowsims.com)",
    spec = "protection",
    name = "Protection",
    talentTree = "warrior",
    apl = "ui/specs/warrior/protection/apls/default.apl.json",
    player = {
        race = "RaceOrc",
        class = "ClassWarrior",
        gear = "ui/specs/warrior/protection/gear_sets/prebis_balanced.gear.json",
        talentsString = "05-05050005-150531120300001351",
        specKey = "protectionWarrior",
        options = {
            classOptions = {
                queueDelay = 250,
                startingRage = 0,
                useBattleShout = true,
                defaultStance = "WarriorStanceDefensive",
                hasBsT2 = false,
                stanceSnapshot = true,
            },
        },
        profession1 = "Engineering",
        profession2 = "Blacksmithing",
        reactionTimeMs = 100, -- apply_defaults.ts: `other.reactionTime || 100` (OtherDefaults sets none)
        distanceFromTarget = 0,
    },
    -- player-facing lines of the in-game description (the user's audit rulings, 2026-10-21)
    notes = {
        "Cooldowns toggle hides: Retaliation, Death Wish, Recklessness (also behind its pack setting, off by default), Sweeping Strikes and the racials (Blood Fury, Berserking, Eureka, Elune's Light).",
        "Low-health defensives use your configured thresholds. When health is hidden, Classic lets WoW show the cue at the same threshold.",
        "Outdoor pulls can use Charge or Attack. Dungeon attacks and Charge preparation require an enemy already fighting you or your party.",
        "Attack starts or resumes melee swings before routine buffs when autoattack is off. Vanguard lets you Charge without swapping stances.",
        "Without a shield, return to Defensive Stance when a dungeon enemy is confirmed to be tanked by you and the switch preserves your Rage.",
        "Grouped pulls favor Thunder Clap on nearby packs and Shield Slam, Revenge or Sunder Armor for immediate threat.",
        "On a controlled single, spend a live Revenge before Shield Slam or talented Bloodthirst. Shield Block can open Revenge or cover pressure when wounded.",
        "Thunder Clap repeats on nearby packs. Routine Sunder stops at one stack on short normal or rare pulls. A lone grouped elite or a group target still engaged after 12 seconds can merit five.",
        "On controlled pulls, use Victory Rush before routine attacks when its full heal fits or only one global cooldown remains in its kill window.",
        "On a controlled, short single-target pull, Execute can finish an enemy from Battle or Berserker Stance when no Rage is needed for mitigation or interrupts.",
        "Allow Target Swaps can suggest spreading Sunder and Rend, or picking up a nearby enemy that is attacking a group member. Thunder Clap gets the first chance to recover it.",
        "Reckless Swings needs low Rage, readable health of at least 75%, an active autoattack and an elite or boss in melee range.",
        "On ordinary pulls, queue Cleave or Heroic Strike above 30 Rage after reserving the next attacks, mitigation and interrupt. Heroic Strike is also an early weapon fallback.",
        "Shield Bash and Pummel cover your current target in PvE. Concussion Blow can stop a cast on a non-boss when you lack a ready interrupt.",
        "Protection saves Rage between casts only for NPC types observed casting interruptible spells. Grouped threat recovery can spend that reserve between casts.",
        "With Allow Target Swaps, Taunt is a last resort after repeated threat attacks fail on the same enemy. Bosses and planned tank swaps stay manual. Use Disarm against an enemy with a disarmable weapon.",
        "Raids and hostile training dummies use the simulator's sustained priority. Between raid bosses, Protection can recover trash attacking a healer or damage dealer. Enable Maintain Demoralizing Shout if assigned.",
        "Against a hostile player in combat, use ready interrupts, Execute in a legal stance, Victory Rush, a Revenge proc and Shield Slam. Heroic Strike spends spare Rage.",
    },
    -- a tank: the raid's tank (the target swings at it) and presets.ts:130-147's healing model (apply_defaults.ts:108-122);
    -- hps 770 at e4ef929e54 (abc0b19e9c: 2.4 x the Pre-BiS gear's 321 damage taken a second; was 815; owner L1154 (4))
    tank = true,
    healingModel = {
        hps = 770,
        cadenceSeconds = 0.3,
        cadenceVariation = 0.64,
        absorbFrac = 0.015,
        burstWindow = 6,
        inspirationUptime = 0.25,
    },
    -- the Revenge window (DB2 5302 Defensive State, 5 s), the kit's revenge_usable; wowsims logged and read it under
    -- Revenge's own ID (25288) before e2842f0a78, read 5302 at e2842f0a78, 25288 again at 4b0030a44b and the trainer
    -- rank's 11601 at a4bb3482df (163727b08: the APL casts the trainer ranks)
    auras = { [11601] = "revenge_usable" },
    -- the default list's `execute` group (isExecutePhase 20%) at a4bb3482df, as Arms and Fury read it
    executePhase = "execute_phase",
    exclusive = { [11556] = true }, -- Demoralizing Shout bids in wowsims's "Demoralizing" category (an exclusive effect)
    -- Sweeping Strikes's effect id (wowdb; the kit's ability is 12292); the Pre-BiS Balanced gear's on-use trinket,
    -- Adaptive Combat Assistant (272437, cast at 0.00 in the a4bb3482df log), as the trinket line (owner L2035 Q2: map
    -- on-use items)
    map = { [12723] = "sweeping_strikes", ["item:272437"] = "use_items" },
    -- the user's tiers (2026-10-21): Revenge 1 (its reactive window); Heroic Strike and Cleave always 2 (the owner's
    -- ruling, 2026-10-22); Victory Rush 1 on its extra line; Shield Slam, Bloodthirst, Mortal Strike and Sunder Armor rotational (untiered)
    focus = { revenge = 1, heroic_strike = 2, cleave = 2 },
    -- Rule 15: the raid debuff, a setting off in game and on in the harness (the user's ruling, 2026-10-21); Thunder
    -- Clap stays always on here, as wowsims has it (the user's ruling: not a Protection option)
    maintenance = { demoralizing_shout = { setting = "maintain_demoralizing_shout", orWhen = "prot_contextual" } },
    condition = { sweeping_strikes = "(prot_sustained&active_enemies>1)|(prot_cleave_targets>1)" },
    guard = {
        last_stand = readableHealth,
        shield_wall = readableHealth,
        stoneform = readableHealth,
        shatter_curse = readableHealth,
        healthstone = readableHealth,
        healing_potion = readableHealth,
        -- The simulator opens with a stance swap for Retaliation. Outdoor and dungeon pulls use the lines below.
        battle_stance = "prot_sustained",
        berserker_stance = "prot_sustained",
        recklessness = "prot_sustained",
        execute = "prot_sustained",
        defensive_stance = "prot_sustained|prot_contextual&equipped.shield",
        retaliation = "prot_sustained",
        bloodrage = "prot_attack_target&(prot_sustained|combat=0&prot_bloodrage_safe)",
        reckless_swings = "prot_sustained",
        shield_block = "prot_sustained&!prot_offtanking&" .. rageBudget("shield_block"),
        shield_slam = "prot_sustained&" .. rageBudget("shield_slam"),
        revenge = "prot_sustained&" .. rageBudget("revenge"),
        thunder_clap = "prot_sustained&" .. rageBudget("thunder_clap"),
        demoralizing_shout = "prot_sustained&" .. rageBudget("demoralizing_shout"),
        rend = "prot_sustained&" .. rageBudget("rend"),
        sunder_armor = "prot_sustained&" .. rageBudget("sunder_armor"),
        heroic_strike = "prot_sustained&(prot_dump_reserve=0|" .. dumpBudget("heroic_strike") .. ")",
        cleave = "prot_sustained&(prot_dump_reserve=0|" .. dumpBudget("cleave") .. ")",
        battle_shout = "prot_attack_target&(prot_sustained|combat=0)&" .. rageBudget("battle_shout"),
        death_wish = "prot_attack_target&(prot_sustained|!prot_threat_spend)&" .. rageBudget("death_wish"),
        sweeping_strikes = rageBudget("sweeping_strikes"),
        bloodthirst = "prot_attack_target&(!prot_ordinary_pull|target.within5&!target.outside5)&"
            .. rageBudget("bloodthirst", targetThreat),
        mortal_strike = "prot_attack_target&" .. rageBudget("mortal_strike", targetThreat),
        blood_fury = "prot_attack_target",
        berserking = "prot_attack_target",
        eureka = "prot_attack_target",
        elunes_light = "prot_attack_target",
    },
    levelingFirst = {
        "defensive_stance,use_off_gcd=1,if="
            .. charge
            .. "&equipped.shield&talent.vanguard.enabled&prot_charge_ready"
            .. "&!buff.defensive_stance.up&(!action.battle_stance.known|!buff.battle_stance.up)&rage.lo<=stance_rage_kept",
        "battle_stance,use_off_gcd=1,if="
            .. charge
            .. "&prot_charge_ready&!buff.battle_stance.up&!talent.vanguard.enabled&rage.lo<=stance_rage_kept",
        "charge,use_off_gcd=1,if=" .. charge,
        "auto_attack,use_off_gcd=1,if=combat=0&prot_start_attack",
    },
    extra = {
        {
            before = "reckless_swings",
            line = "shield_bash,if=warrior_pvp_interrupt|"
                .. interruptWindow
                .. "&debuff.casting.v2=0&prot_interrupt_window",
        },
        {
            before = "reckless_swings",
            line = "pummel,if=warrior_pvp_interrupt|" .. interruptWindow .. "&debuff.casting.v2=0",
        },
        {
            before = "reckless_swings",
            line = "concussion_blow,use_off_gcd=1,if="
                .. interruptWindow
                .. "&toggle.interrupts&debuff.concussion_blow.down&!boss&!target.is_boss"
                .. "&(!action.shield_bash.known|!action.shield_bash.ready|debuff.casting.v2=1)"
                .. "&(!action.pummel.known|!action.pummel.ready|debuff.casting.v2=1)",
        },
        -- Hand the same settings to the client when the health band could be stale, including across a pull.
        {
            before = "death_wish",
            line = "last_stand,use_off_gcd=1,display_below=settings.last_stand_health,if="
                .. healthCue
                .. "&!buff.last_stand.up&(!action.shield_wall.known|!buff.shield_wall.up)",
        },
        {
            before = "death_wish",
            line = "shield_wall,display_below=settings.shield_wall_health,if="
                .. healthCue
                .. "&!buff.shield_wall.up&(!action.last_stand.known|!buff.last_stand.up)",
        },
        -- Preserve this pack's existing cleanse-only policy now that the shared racial also permits mitigation.
        {
            before = "death_wish",
            line = "stoneform,display_below=settings.stoneform_health,if="
                .. healthCue
                .. "&"
                .. noMajorDefense
                .. "&(buff.dispellable_poison.up|buff.dispellable_disease.up)",
        },
        {
            before = "death_wish",
            line = "shatter_curse,display_below=settings.shatter_curse_health,if="
                .. healthCue
                .. "&"
                .. noMajorDefense,
        },
        {
            before = "death_wish",
            line = "healthstone,use_off_gcd=1,display_below=settings.healthstone_health,if=" .. healthCue,
        },
        {
            before = "death_wish",
            line = "healing_potion,use_off_gcd=1,display_below=settings.healing_potion_health,if=combat>0&"
                .. healthCue,
        },
        {
            before = "death_wish",
            line = "execute,if=prot_finishing_pull&prot_controlled_finisher&execute_phase" .. melee,
        },
        {
            before = "death_wish",
            line = "defensive_stance,use_off_gcd=1,if=prot_contextual&combat>0&!buff.defensive_stance.up&(equipped.shield|prot_shieldless_tanking)",
        },
        { before = "death_wish", line = "taunt,use_off_gcd=1,if=prot_last_resort_taunt" },
        {
            before = "death_wish",
            line = "shield_block,use_off_gcd=1,if=toggle.defensives&buff.shield_block.down&prot_recovery_block",
        },
        {
            before = "death_wish",
            line = "thunder_clap,if=prot_clap_pickup&" .. rageBudget("thunder_clap", "prot_clap_pickup"),
        },
        { before = "death_wish", line = "recover_threat,use_off_gcd=1,if=prot_recovery_pack" },
        { before = "death_wish", line = "auto_attack,use_off_gcd=1,if=combat>0&prot_start_attack" },
        { before = "death_wish", line = "victory_rush,focus=1,display_below=90,if=" .. safeVictoryRush },
        {
            before = "death_wish",
            line = "victory_rush,focus=1,if=" .. safeVictoryRush .. "&buff.victorious.remains<=gcd.max",
        },
        {
            before = "death_wish",
            line = "bloodrage,use_off_gcd=1,if=" .. contextual .. "&prot_current_rage<=25&prot_bloodrage_safe",
        },
        { before = "sweeping_strikes", line = "reckless_swings,if=prot_reckless_safe" },
        { before = "sweeping_strikes", line = "execute,if=" .. pvpMelee .. "&execute_phase" },
        { before = "sweeping_strikes", line = "victory_rush,focus=1,if=" .. pvpMelee },
        { before = "sweeping_strikes", line = "revenge,focus=1,if=" .. pvpMelee },
        { before = "sweeping_strikes", line = "shield_slam,if=" .. pvpMelee },
        {
            before = "sweeping_strikes",
            line = "heroic_strike,use_off_gcd=1,focus=2,if=" .. pvpMelee .. "&(!action.revenge.known|rage.lo>=50)",
        },
        {
            before = "sweeping_strikes",
            line = "thunder_clap,if=prot_nearby_enemies>1&" .. rageBudget("thunder_clap", packThreat),
        },
        -- Keep the existing Slam-first order for bosses and immediate threat recovery.
        {
            before = "sweeping_strikes",
            line = "shield_block,use_off_gcd=1,if=" .. ordinary .. "&" .. block .. "&prot_opening_block",
        },
        {
            before = "sweeping_strikes",
            line = "shield_slam,if=" .. threatAttacks .. "&!(" .. ordinary .. ")&" .. slamBudget,
        },
        {
            before = "sweeping_strikes",
            line = "revenge,focus=1,if=" .. threatAttacks .. "&" .. rageBudget("revenge", targetThreat),
        },
        {
            before = "sweeping_strikes",
            line = "shield_slam,if=" .. ordinary .. melee .. "&" .. rageBudget("shield_slam"),
        },
        {
            before = "sweeping_strikes",
            line = "bloodthirst,if=" .. ordinary .. melee .. "&" .. rageBudget("bloodthirst"),
        },
        {
            before = "sweeping_strikes",
            line = "sunder_armor,if=" .. groupedThreat .. "&" .. rageBudget("sunder_armor", targetThreat),
        },
        { before = "sweeping_strikes", line = "victory_rush,focus=1,if=" .. contextual .. melee },
        { before = "sweeping_strikes", line = "execute,if=prot_controlled_finisher&execute_phase" .. melee },
        {
            before = "sweeping_strikes",
            line = "sunder_armor,if="
                .. durableSingle
                .. melee
                .. "&!solo&!execute_phase&(debuff.sunder_armor.stack<5|debuff.sunder_armor.remains<=3)&"
                .. rageBudget("sunder_armor"),
        },
        {
            before = "sweeping_strikes",
            line = "thunder_clap,if=" .. durableSingle .. "&prot_melee_target&debuff.thunder_clap.down&" .. rageBudget(
                "thunder_clap"
            ),
        },
        {
            before = "sweeping_strikes",
            line = "battle_shout,if="
                .. contextual
                .. "&!"
                .. packThreat
                .. "&!prot_finishing_pull&buff.battle_shout.remains<=10&"
                .. rageBudget("battle_shout"),
        },
        {
            before = "sweeping_strikes",
            line = "demoralizing_shout,if=prot_shout_targets>0&!"
                .. packThreat
                .. "&toggle.defensives&!execute_phase&!prot_finishing_pull"
                .. "&debuff.demoralizing_shout.down&(prot_shout_targets>1|prot_melee_target)&"
                .. rageBudget("demoralizing_shout"),
        },
        {
            before = "sweeping_strikes",
            line = "thunder_clap,if=prot_nearby_enemies>0&debuff.thunder_clap.down&prot_melee_target&!prot_short_pull&"
                .. rageBudget("thunder_clap", packThreat),
        },
        {
            before = "sweeping_strikes",
            line = "shield_block,use_off_gcd=1,if=prot_contextual&combat>0&" .. block .. "&!prot_finishing_pull",
        },
        -- Leave room for incoming Rage before spending more GCDs on Rend/Sunder. The guide's main
        -- abilities still lead, and the usual reserve and end-of-pull pooling rules still apply.
        {
            before = "sweeping_strikes",
            line = "cleave,use_off_gcd=1,focus=2,if=prot_cleave_targets>1&prot_current_rage>=80&"
                .. dumpBudget("cleave"),
        },
        {
            before = "sweeping_strikes",
            line = "heroic_strike,use_off_gcd=1,focus=2,if="
                .. contextual
                .. melee
                .. "&prot_cleave_targets<=1&(prot_finishing_pull|!(arms_open_world&arms_short_pull&execute_phase))&prot_current_rage>=80&"
                .. dumpBudget("heroic_strike"),
        },
        {
            before = "sweeping_strikes",
            line = "rend,if="
                .. contextual
                .. melee
                .. "&!"
                .. packThreat
                .. "&!arms_skip_rend&!execute_phase&!prot_finishing_pull&debuff.rend.down"
                .. "&(!action.revenge.known|!prot_short_pull)&"
                .. rageBudget("rend"),
        },
        {
            before = "sweeping_strikes",
            line = "rend,other_target=1,if="
                .. contextual
                .. melee
                .. "&prot_rend_spread_targets>1&active_dot.rend<prot_rend_spread_targets&"
                .. dumpBudget("rend"),
        },
        {
            before = "sweeping_strikes",
            line = "sunder_armor,if="
                .. contextual
                .. melee
                .. "&!execute_phase&!prot_finishing_pull&debuff.sunder_armor.stack=0&(!prot_short_pull|prot_current_rage>=25)&"
                .. rageBudget("sunder_armor"),
        },
        {
            before = "sweeping_strikes",
            line = "sunder_armor,other_target=1,if="
                .. contextual
                .. melee
                .. "&!solo&prot_spread_targets>1&active_dot.sunder_armor<prot_spread_targets&"
                .. dumpBudget("sunder_armor"),
        },
        {
            before = "sweeping_strikes",
            line = "sunder_armor,if="
                .. contextual
                .. melee
                .. "&!execute_phase&!prot_short_pull&debuff.sunder_armor.stack>0"
                .. "&(debuff.sunder_armor.stack<5|debuff.sunder_armor.remains<=3)&"
                .. rageBudget("sunder_armor"),
        },
        {
            before = "sweeping_strikes",
            line = "cleave,use_off_gcd=1,focus=2,if=prot_cleave_targets>1&(!prot_ordinary_pull|prot_current_rage>30)&"
                .. dumpBudget("cleave"),
        },
        {
            before = "sweeping_strikes",
            line = "heroic_strike,use_off_gcd=1,focus=2,if="
                .. contextual
                .. melee
                .. "&prot_cleave_targets<=1&(prot_finishing_pull|!(arms_open_world&arms_short_pull&execute_phase))&"
                .. "(!prot_ordinary_pull|prot_current_rage>30|!action.rend.known&!action.sunder_armor.known&!action.revenge.known)&"
                .. dumpBudget("heroic_strike"),
        },
        -- The simulator has no kill window. Keep the original max-level placement before Bloodthirst.
        { before = "bloodthirst", last = true, line = "victory_rush,focus=1,if=prot_sustained" },
    },
}
