-- Shared WoW Forever Rogue priorities for questing and nonraid PvE. Each recipe keeps its pinned sustained rotation.
local function addPvE(recipe)
    local spec = recipe.spec
    local field = "rogue_field_damage&!rogue_reserve_kick"
    local attacking = field .. "&!stealthed.all"
    local fighting = attacking .. "&combat>0"
    local meleePvE = "combat>0&rogue_pve_target&rogue_engaged&rogue_melee&rogue_attack_allowed"
    local casting = "(" .. meleePvE .. "&pve_priority_interrupt|rogue_pvp_damage)&debuff.casting.up"
    local canGarrote = "rogue_garrote&debuff.garrote.down"
    local ghostlyGarrote = fighting .. "&rogue_durable&buff.ghostly_strike_next.up&" .. canGarrote
    local dagger = "main_hand.dagger&rogue_behind"
    local backstabReady = "action.backstab.known&!action.backstab.disabled&" .. dagger
    local shank = fighting .. "&off_hand.size>0&rogue_shank_room"
    local points = "combo_points.current"
    local openerRoom = "(" .. points .. "<4|" .. points .. "=4&!talent.initiative.enabled)"
    local normalOpener = "rogue_opening_attack&" .. openerRoom
    local noCheapShot = "(!action.cheap_shot.known|debuff.cheap_shot.down)"
    local noKidneyShot = "(!action.kidney_shot.known|debuff.kidney_shot.down)"
    local noGhostlyStrike = "(!action.ghostly_strike.known|buff.ghostly_strike.down)"
    local cheapShot = "rogue_stunnable&"
        .. noCheapShot
        .. "&"
        .. noKidneyShot
        .. (spec == "subtlety" and "&(solo|rogue_pvp_melee)" or "&(solo|target.is_targeting_player|rogue_pvp_melee)")

    recipe.notes = {
        "Leveling priorities follow the WoW Forever guides from Wowhead and Icy Veins and use the Rogue's trained spells, talents and weapons.",
        "The sustained raid damage priority follows the pinned WoWSims build.",
        "Poison reminders and each hand's preference have their own Rogue settings. Selecting a living, attackable NPC out of combat can cue a ready Stealth on a hidden Primary.",
    }
    recipe.settings = { evasion_health = { default = 50, desc = "player health threshold, percent" } }
    recipe.levelingFirst = {
        "stealth,use_off_gcd=1,if=combat=0&!stealthed.all&rogue_prepare_stealth",
        "will_to_survive,if=rogue_alive&!stealthed.all&rogue_stunned",
        "will_of_the_forsaken,if=rogue_alive&!stealthed.all&rogue_forsaken_control",
        "escape_artist,if=rogue_alive&!stealthed.all&rogue_movement_control&buff.escape_artist.down",
        "stoneform,if=rogue_alive&!stealthed.all&(buff.dispellable_poison.up|buff.dispellable_disease.up)&buff.stoneform.down",
        "shatter_curse,if=rogue_alive&!stealthed.all&buff.dispellable_curse.up&buff.shatter_curse.down",
        "rapid_regeneration,use_off_gcd=1,display_below=60,if=rogue_can_recover&buff.rapid_regeneration.down",
        "read_ley_line,display_below=80,if=toggle.defensives&rogue_can_recover&buff.energized.down",
        "instant_poison,use_off_gcd=1,label=Main Hand,if=rogue_can_poison&main_hand.size>0&buff.main_hand_enchant.down&rogue_poison_main=1",
        "deadly_poison,use_off_gcd=1,label=Main Hand,if=rogue_can_poison&main_hand.size>0&buff.main_hand_enchant.down&rogue_poison_main=2",
        "deadly_poison,use_off_gcd=1,label=Off Hand,if=rogue_can_poison&off_hand.size>0&buff.off_hand_enchant.down&rogue_poison_off=2",
        "instant_poison,use_off_gcd=1,label=Off Hand,if=rogue_can_poison&off_hand.size>0&buff.off_hand_enchant.down&(rogue_poison_off=1|rogue_poison_off=2&settings.off_hand_poison='auto')",
    }
    recipe.leveling = {
        -- The pinned builder gate uses spellbook knowledge. Honor disabled builders and weapon swaps under its hold.
        {
            line = "sinister_strike,if=rogue_sustained&!rogue_hold_opening_stealth&"
                .. points
                .. "<5&(action.mutilate.known|action.hemorrhage.known)&!rogue_mutilate&!rogue_hemorrhage",
            inheritHold = true,
        },
    }

    -- Hide the setting's branches while their chosen ability cannot be used with the current kit.
    recipe.settingGuards = {
        use_backstab = backstabReady,
        use_expose_armor = "action.expose_armor.known&!action.expose_armor.disabled",
    }

    -- Guard the generated damage lines in short-pull contexts, including the ones inside racial sequences.
    recipe.guard = {}
    for _, key in ipairs({
        "garrote",
        "vanish",
        "preparation",
        "blood_fury",
        "blade_flurry",
        "berserking",
        "shank",
        "adrenaline_rush",
        "elunes_light",
        "eureka",
        "thistle_tea",
        "premeditation",
        "death_mark",
        "rupture",
        "slice_and_dice",
        "cold_blood",
        "eviscerate",
        "ghostly_strike",
        "mutilate",
        "hemorrhage",
        "sinister_strike",
    }) do
        recipe.guard[key] = "rogue_sustained"
    end
    for _, key in ipairs({ "death_mark", "rupture", "eviscerate", "ghostly_strike", "hemorrhage", "sinister_strike" }) do
        recipe.guard[key] = "rogue_sustained&!rogue_hold_opening_stealth"
    end
    -- For early Eviscerate, keep the translated thresholds and require usable weapons for the selected builder.
    recipe.guard.eviscerate = recipe.guard.eviscerate
        .. "&(combo_points.current>=5|rogue_mutilate|target.time_to_die<=6|settings.use_backstab&"
        .. backstabReady
        .. ")"
    recipe.guard.shank = "rogue_sustained&off_hand.size>0&!rogue_hold_opening_stealth"
    recipe.guard.mutilate = "rogue_sustained&rogue_mutilate&!rogue_hold_opening_stealth"
    recipe.guard.garrote = "rogue_sustained&!rogue_hold_opening_stealth"
    recipe.guard.ambush = "rogue_sustained&" .. dagger
    recipe.guard.backstab = "rogue_sustained&!rogue_hold_opening_stealth"
    recipe.guard.maintain_expose = "rogue_sustained&!rogue_hold_opening_stealth"
    recipe.guard.stealth = "rogue_planned_pull&rogue_stealth_context&!rogue_prepare_stealth"
    local racialMitigation = "rogue_alive&!stealthed.all&!rogue_incapacitated"
    recipe.guard.stoneform = racialMitigation
    recipe.guard.shatter_curse = racialMitigation
    -- Prepull cooldowns are useful for planned encounters. Don't use them on a selected idle dungeon mob.
    recipe.guard["precombat #1"] = { expect = "blade_flurry", cond = "rogue_planned_pull&!rogue_field" }
    recipe.guard["precombat #2"] = { expect = "premeditation", cond = "rogue_planned_pull&!rogue_field" }

    recipe.extra = {}
    local function add(line)
        -- The original sustained Garrote stays last. Anchoring the first Garrote would move later additions ahead
        -- of our newly inserted openers and proc follow-ups, defeating the order below.
        recipe.extra[#recipe.extra + 1] = { before = "garrote", last = true, line = line }
    end

    add("kick,if=" .. casting .. "&!stealthed.all&debuff.casting.v2=0")
    add(
        "kidney_shot,if="
            .. casting
            .. "&rogue_stunnable&!stealthed.all&"
            .. noCheapShot
            .. "&debuff.kidney_shot.down"
            .. "&(!action.kick.known|cooldown.kick.remains>=debuff.casting.remains|debuff.casting.v2=1)&"
            .. points
            .. ">=2"
    )
    add("healthstone,use_off_gcd=1,display_below=30,if=!health.known&combat>0&rogue_pve_target&!stealthed.all")
    add("healing_potion,use_off_gcd=1,display_below=40,if=!health.known&combat>0&rogue_pve_target&!stealthed.all")
    add("stoneform,display_below=65,if=combat>0&rogue_pve_context&rogue_danger&!stealthed.all&buff.stoneform.down")
    add("evasion,use_off_gcd=1,if=rogue_field&rogue_danger&!stealthed.all&solo&" .. noGhostlyStrike)
    add(
        "evasion,use_off_gcd=1,if=health.known&health.pct<=settings.evasion_health"
            .. "&(rogue_sustained|rogue_field&!solo&rogue_danger)&!stealthed.all&"
            .. noGhostlyStrike
    )
    add(
        "evasion,use_off_gcd=1,display_below=settings.evasion_health,if=rogue_pvp_pressure&!stealthed.all&"
            .. noGhostlyStrike
    )
    add(
        "evasion,use_off_gcd=1,display_below=65,if=!health.known&rogue_field&rogue_danger&!stealthed.all&!solo&"
            .. noGhostlyStrike
    )
    add("feint,if=" .. meleePvE .. "&!solo&!stealthed.all&rogue_high_threat&debuff.casting.down")

    -- Riposte's parry window comes from client usability. Any field build can learn the talent;
    -- Combat also retains its existing sustained Riposte recommendation.
    local riposte = spec == "combat" and ("(rogue_sustained|" .. fighting .. ")") or fighting
    add("riposte,use_off_gcd=1,focus=1,if=" .. riposte .. "&energy.lo>=action.riposte.cost")

    if spec == "subtlety" then
        add("premeditation,use_off_gcd=1,if=rogue_opening_attack&" .. points .. "<=2")
        add("ambush,focus=1,if=" .. normalOpener .. "&" .. dagger)
    else
        add(
            "ambush,if="
                .. normalOpener
                .. "&"
                .. dagger
                .. "&rogue_pve_target&rogue_field&!rogue_durable&(talent.improved_ambush.enabled|buff.remorseless.up)"
        )
    end
    add("cheap_shot,if=rogue_opening_attack&" .. points .. "<4&" .. cheapShot)
    add("garrote,focus=1,if=" .. normalOpener .. "&rogue_durable&" .. canGarrote)
    if spec ~= "subtlety" then
        add("ambush,if=" .. normalOpener .. "&" .. dagger)
    end
    add("backstab,if=rogue_opening_attack&" .. points .. "<5&" .. dagger)
    -- Being stealthed at melee range expresses intent to attack, including a selected idle dungeon target.
    -- If a special opener cannot be used, offer a legal strike or finisher instead of an indefinitely empty queue.
    add("eviscerate,if=rogue_opening_attack&" .. points .. ">=4")
    add("mutilate,if=rogue_opening_attack&rogue_mutilate&" .. points .. "<5")
    add("hemorrhage,if=rogue_opening_attack&" .. points .. "<5")
    add("sinister_strike,if=rogue_opening_attack&" .. points .. "<5")
    add("auto_attack,use_off_gcd=1,if=rogue_start_attack")
    local racialBurst = fighting
        .. "&!rogue_incapacitated&(rogue_durable|rogue_melee_enemies>=2|settings.pve_continuous_combat)"
    add("blood_fury,use_off_gcd=1,if=" .. racialBurst .. "&energy.lo>=40&buff.blood_fury.down")
    add("berserking,use_off_gcd=1,if=" .. racialBurst .. "&energy.lo>=40&buff.berserking.down")
    add("elunes_light,use_off_gcd=1,if=" .. racialBurst .. "&energy.lo>=40&buff.elunes_light.down")
    add("eureka,use_off_gcd=1,if=" .. racialBurst .. "&energy.lo>=90&buff.eureka.down")
    add("garrote,focus=1,if=" .. ghostlyGarrote .. "&" .. openerRoom)
    add("ambush,focus=1,if=" .. fighting .. "&buff.ghostly_strike_next.up&" .. dagger .. "&" .. openerRoom)

    -- This recovery branch precedes waiting finishers. It cannot spend combo points or assume a hidden Energy gain.
    add("shank,if=" .. fighting .. "&rogue_shank_finisher")

    add("blade_flurry,if=" .. fighting .. "&rogue_melee_enemies>=2")
    add(
        "adrenaline_rush,if="
            .. fighting
            .. "&energy.hi<=50&(!action.slice_and_dice.known|buff.slice_and_dice.up)&(rogue_melee_enemies>=2|rogue_durable)"
    )

    -- Target-bound points disappear on death. Preserve Slice and Dice when it can carry over to another pull.
    local carryBuff = "(rogue_melee_enemies>=2|settings.pve_continuous_combat)"
    add(
        "eviscerate,if="
            .. fighting
            .. "&"
            .. points
            .. ">=3&rogue_finishing_target"
            .. "&(!action.slice_and_dice.known|buff.slice_and_dice.remains>1|!"
            .. carryBuff
            .. ")"
    )
    if spec == "subtlety" then
        add(
            "rupture,focus=1,if="
                .. fighting
                .. "&rogue_durable&!rogue_finishing_target&action.hemorrhage.known&!talent.flawless_execution.enabled&debuff.rupture.down&"
                .. points
                .. "=5"
        )
        add(
            "death_mark,if="
                .. fighting
                .. "&rogue_durable&!rogue_finishing_target&debuff.death_mark.down&"
                .. points
                .. "=5"
        )
    end

    add(
        "slice_and_dice,focus=1,if="
            .. fighting
            .. "&(rogue_durable|"
            .. carryBuff
            .. ")&buff.slice_and_dice.remains<=1&"
            .. points
            .. ">=2"
    )
    if spec ~= "subtlety" then
        add(
            "rupture,focus=1,if="
                .. fighting
                .. "&rogue_durable&!rogue_finishing_target&!talent.flawless_execution.enabled&debuff.rupture.down&(!action.slice_and_dice.known|buff.slice_and_dice.up)&"
                .. points
                .. "=5"
        )
    end
    add(
        "cold_blood,use_off_gcd=1,if="
            .. fighting
            .. "&"
            .. points
            .. "=5&(!action.eviscerate.known|energy.lo>=action.eviscerate.cost)"
    )
    local backstab = "action.backstab.known&!action.backstab.disabled&" .. dagger
    local talentedBackstab = backstab .. "&talent.puncturing_wounds.enabled"
    local mutiBuilder = spec == "subtlety" and "(rogue_mutilate&!rogue_hemorrhage)" or "rogue_mutilate"
    local finish = "("
        .. points
        .. "=5|"
        .. points
        .. "=4&("
        .. mutiBuilder
        .. "|(!rogue_hemorrhage&"
        .. talentedBackstab
        .. ")))"
    add("eviscerate,if=" .. attacking .. "&" .. finish)
    add("shank,if=" .. shank .. "&" .. points .. "<5")

    add(
        "ghostly_strike,if="
            .. fighting
            .. "&"
            .. points
            .. "<5&buff.ghostly_strike_next.down&(!action.evasion.known|buff.evasion.down)"
    )
    -- A mixed tree can train either signature builder. If both are available, use the active pack's preference.
    local build = attacking .. "&" .. points .. "<5"
    local muti = "mutilate,if=" .. build .. "&rogue_mutilate"
    local hemo = "hemorrhage,if=" .. build
    if spec == "subtlety" then
        add(hemo)
        add(muti .. "&!rogue_hemorrhage")
    else
        add(muti)
        add(hemo .. "&!rogue_mutilate")
    end
    local fallback = build .. "&!rogue_mutilate&!rogue_hemorrhage"
    local daggerBuilder = spec == "assassination" and backstab or talentedBackstab
    add("backstab,if=" .. fallback .. "&" .. daggerBuilder)
    add("sinister_strike,if=" .. fallback .. "&!(" .. daggerBuilder .. ")")
    return recipe
end

return addPvE
