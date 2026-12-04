-- tests/Forever/fury_spec.lua: the Fury kit on the headless engine: a booted Fury Warrior (helpers/warrior_world.lua's
-- character plus Bloodthirst) on its default priority, Fury (wowsims.com).
local headless = require("Game.harness.headless")
local ww = require("Forever.helpers.warrior_world")

local BLOODTHIRST = 23881

local H, st

-- A Fury Warrior in `stance`, in melee with a level 60 target.
local function boot(stance)
    local c = ww.character()
    c.instanceType = "raid" -- this fixture exercises Victory Rush in the sustained WoWSims priority
    c.known[#c.known + 1] = BLOODTHIRST
    local talents = {}
    for k, v in pairs(ww.TALENTS) do
        talents[k] = v
    end
    talents[BLOODTHIRST] = 1
    c.talents, c.form = talents, ww.FORM[stance]
    H = headless.new({ character = c, pack = "Fury (wowsims.com)" })
    assert.are.same({}, H.loadErrors)
    H.ctl.inRange.target, H.ctl.level.target = true, 60
    H.Fire("PLAYER_TARGET_CHANGED")
    assert(headless.cycle(H, H.ctl.now + 0.2))
    st = H.Hekili.State
    st.reset("Primary", true) -- the now-state: the cycle's prediction may have simulated a stance return
    assert.is_true(st.buff[stance].up, stance)
end

describe("the Fury kit", function()
    -- The window (Victorious, 20 s) and the 30 s cooldown run apart: a cast is predicted only while both allow it.
    it("refuses Victory Rush when its cooldown ends after Victorious, and allows it when it ends inside", function()
        boot("berserker_stance")
        st.applyBuff("victorious", 5)
        st.cooldown.victory_rush.expires = st.query_time + 12
        st.advance(12)
        assert.is_true(st.cooldown.victory_rush.ready)
        assert.is_false(st.buff.victorious.up)
        assert.is_false((st:IsUsable("victory_rush")))
        st.reset("Primary", true)
        st.applyBuff("victorious", 5)
        st.cooldown.victory_rush.expires = st.query_time + 3
        st.advance(3)
        assert.is_true(st.cooldown.victory_rush.ready)
        assert.is_true(st.buff.victorious.up)
        assert.is_true((st:IsUsable("victory_rush")))
    end)

    -- The recipe's extra line (the user's ruling, 2026-10-21): Victory Rush, free, just above Bloodthirst.
    it("recommends Victory Rush ahead of Bloodthirst inside Victorious, and never outside it", function()
        boot("berserker_stance")
        H.ctl.combat = true
        H.Fire("PLAYER_REGEN_DISABLED")
        H.ctl.auras.target.HARMFUL[1] = { -- Sunder Armor at 5: the list's Sunder lines stand aside
            name = "Sunder Armor",
            spellId = H.Hekili.Class.auras.sunder_armor.id,
            expirationTime = H.ctl.now + 30,
            duration = 30,
            applications = 5,
            sourceUnit = "player",
        }
        H.Fire("UNIT_AURA", "target")
        local function first()
            assert(headless.cycle(H, H.ctl.now + 0.2))
            local p = H.Hekili.Engine.Output.Primary
            local names = {} -- the on-GCD queue: an off-GCD line (Bloodrage) rides beside it
            for i = 1, p.count do
                local n = p.recs[i].actionName
                if H.Hekili.Class.abilities[n].gcd ~= "off" then
                    names[#names + 1] = n
                end
            end
            return names
        end
        local function pos(names, n)
            for i, v in ipairs(names) do
                if v == n then
                    return i
                end
            end
        end
        -- re-pin e2842f0a78: wowsims's plain Whirlwind now leads Bloodthirst, so the line sits below it
        local closed = first()
        assert.is_not_nil(pos(closed, "bloodthirst"), table.concat(closed, " "))
        assert.is_nil(pos(closed, "victory_rush"), table.concat(closed, " "))
        H.ctl.usable[402927] = { true, false } -- a kill with XP: the client's usability flips
        H.Fire("SPELL_UPDATE_USABLE")
        local open = first()
        local v, b = pos(open, "victory_rush"), pos(open, "bloodthirst")
        assert.is_true(v ~= nil and (b == nil or v < b), table.concat(open, " "))
    end)
end)

describe("Fury leveling and nonraid PvE recommendations", function()
    local fixture = require("Forever.helpers.protection_leveling")
    local function fight(level, rage, options)
        options = options or {}
        options.pack = "Fury (wowsims.com)"
        options.form = options.form or 1
        options.classification = options.classification or "normal"
        return fixture.warrior(level, rage, options)
    end

    local function applyTargetAura(H, id, duration, stacks)
        local auras = H.ctl.auras.target.HARMFUL
        auras[#auras + 1] = {
            spellId = id,
            duration = duration,
            expirationTime = H.ctl.now + duration,
            applications = stacks or 1,
            sourceUnit = "player",
        }
        H.Fire("UNIT_AURA", "target")
    end

    local function cooldown(H, id, seconds)
        H.ctl.cooldown[id] = { isActive = true, isOnGCD = false, startTime = H.ctl.now, duration = seconds }
        H.Fire("SPELL_UPDATE_COOLDOWN")
    end

    local function proc(H, id)
        assert.is_true(H.ctl.known[id], "spell must be learned")
        H.ctl.usable[id] = { true, false }
        H.Fire("SPELL_UPDATE_USABLE")
    end

    local function dodgeInBerserker(H)
        H.ctl.usable[7887] = { false, false } -- the client cannot expose Overpower in Berserker Stance
        H.Fire("PLAYER_SWING", 2.1, 0)
        H.ctl.now = H.ctl.now + 0.48
        H.Fire("UNIT_COMBAT", "target", "DODGE", "", 0, 1)
        fixture.read(H, 1.5) -- the melee ticket settles the observed dodge
        assert.is_true(H.ns.VirtualState.Window("overpower"))
    end

    local function addMeleeEnemy(H)
        H.ctl.guid.nameplate1 = "Creature-0-0-0-0-347-000003"
        H.ctl.exists.nameplate1, H.ctl.exists.nameplate1target = true, true
        H.ctl.unitIs.nameplate1target = "player"
        H.ctl.unitCombat.nameplate1 = true
        H.ctl.distance.nameplate1 = 4
        H.Fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
    end

    local function outerEnemyRange(H, upper)
        H.ctl.distance.nameplate1 = 7
        local ranges = H.ns.Facade.LibRangeCheck
        local getRange = ranges.GetRange
        ranges.GetRange = function(self, unit, ...)
            if unit == "nameplate1" then
                return 5, upper
            end
            return getRange(self, unit, ...)
        end
    end

    local function goreDrinkerActive(H)
        local buffs = H.ctl.auras.player.HELPFUL
        buffs[#buffs + 1] = { spellId = 1323969, expirationTime = H.ctl.now + 8, applications = 3 }
        H.Fire("UNIT_AURA", "player")
    end

    -- The level 38 guide has Gore Drinker, Reckless Swings and one Improved Whirlwind point.
    -- Exercise the attacks available between casts of Reckless Swings.
    local function guide(rage, options)
        options = options or {}
        options.dualWield = true
        options.talents = { [1323967] = 2, [1329555] = 1, [1310315] = 1 }
        local H = fight(38, rage, options)
        cooldown(H, 1329555, 15)
        return H
    end

    local function immediate(H)
        local action = fixture.read(H, 0.2)
        local slot = H.Hekili.Engine.Output.Primary.recs[1]
        return slot and slot.time == 0 and action or nil
    end

    it("keeps Battle Stance on an ordinary single and spends a ready Overpower even with banked Rage", function()
        local H = guide(65)
        proc(H, 7887)
        assert.are.equal("overpower", immediate(H))
        assert.is_false(H.Hekili.State.action.bloodthirst.known)
        assert.is_true(H.Hekili.State.action.whirlwind.known)

        H = guide(8)
        assert.are_not.equal("berserker_stance", immediate(H))
        H = guide(24, { form = 3 })
        dodgeInBerserker(H)
        assert.are_not.equal("battle_stance", immediate(H), "switch would discard banked Rage")
        H = guide(8, { form = 3 })
        dodgeInBerserker(H)
        assert.are.equal("battle_stance", immediate(H))
        H.ctl.form = 1
        H.Fire("UPDATE_SHAPESHIFT_FORM")
        proc(H, 7887)
        assert.are.equal("overpower", immediate(H))

        H = guide(8, { form = 3 })
        dodgeInBerserker(H)
        H.Hekili.Engine.settings.specs[H.Hekili.State.spec.id].abilities.battle_stance.disabled = true
        assert.are_not.equal("battle_stance", immediate(H), "player disabled stance changes")
        H = guide(3, { form = 3 })
        dodgeInBerserker(H)
        assert.are_not.equal("overpower", immediate(H), "insufficient Rage for the proc")
    end)

    it("uses Victory Rush on a single before Overpower and takes learned Bloodthirst before both", function()
        local H = guide(35)
        proc(H, 7887)
        proc(H, 402927)
        assert.are.equal("victory_rush", immediate(H))
        H = fight(40, 50, { dualWield = true, talents = { [BLOODTHIRST] = 1 } })
        proc(H, 7887)
        proc(H, 402927)
        assert.are.equal("bloodthirst", immediate(H))
    end)

    it("changes the priority of the same kill proc when a second enemy reaches melee", function()
        local H = guide(35)
        addMeleeEnemy(H)
        proc(H, 402927)
        proc(H, 7887)
        assert.are.equal("overpower", immediate(H))

        H = guide(35, { form = 3 })
        addMeleeEnemy(H)
        proc(H, 402927)
        assert.are.equal("berserker_rage", immediate(H), "Gore Drinker is down")
        goreDrinkerActive(H)
        assert.are.equal("demoralizing_shout", immediate(H), "two attackers with no shout")
        applyTargetAura(H, 11554, 30)
        assert.are.equal("whirlwind", immediate(H), "the shout is already active")
        cooldown(H, 1680, 10)
        assert.are.equal("victory_rush", immediate(H), "Whirlwind is cooling")

        H = fight(40, 50, { dualWield = true, form = 3, talents = { [BLOODTHIRST] = 1 } })
        addMeleeEnemy(H)
        proc(H, 402927)
        assert.are.equal("bloodthirst", immediate(H), "Bloodthirst leads shout, Whirlwind and Victory Rush")
    end)

    it("builds armor stacks on a leveling boss and spends the opening global on a ready attack at five", function()
        for _, row in ipairs({
            { 0, 30, "sunder_armor" },
            { 4, 30, "sunder_armor" },
            { 5, 2, "bloodthirst" },
            { 5, 30, "bloodthirst" },
            { 5, 2, "sunder_armor", "maintain" },
            { 0, 30, "bloodthirst", "none" },
        }) do
            local H = fight(40, 60, {
                instance = "party",
                group = 5,
                boss = true,
                dualWield = true,
                talents = { [BLOODTHIRST] = 1 },
            })
            if row[1] > 0 then
                applyTargetAura(H, 8380, row[2], row[1])
            end
            if row[4] then
                assert.is_true(H.ns.SetSpecSetting(H.Hekili.State.spec.id, "sunder_armor", row[4]))
            end
            assert.are.equal(row[3], immediate(H), row[1] .. " stacks for " .. row[2] .. " seconds")
        end
    end)

    it("opens with trained Charge only at a legal distance from Battle Stance", function()
        for _, distance in ipairs({ 3, 20, 30 }) do
            local H = guide(0, { distance = distance, prepull = true })
            assert.are.equal(distance == 20, immediate(H) == "charge", "distance " .. distance)
        end
    end)

    it("returns to Battle Stance after combat even with no target and stops prompting once there", function()
        local H = guide(8, { form = 3 })
        immediate(H)
        H.ctl.combat, H.ctl.current[6603], H.ctl.unitCombat.target = false, false, false
        H.ctl.exists.target, H.ctl.exists.targettarget = false, false
        H.ctl.guid.target, H.ctl.unitIs.targettarget = nil, nil
        H.Fire("PLAYER_REGEN_ENABLED")
        H.Fire("PLAYER_TARGET_CHANGED")
        assert.are.equal("battle_stance", immediate(H))
        H.ctl.form = 1
        H.Fire("UPDATE_SHAPESHIFT_FORM")
        assert.are_not.equal("battle_stance", immediate(H))
        assert.are_not.equal("berserker_stance", immediate(H))
    end)

    it("prepares the default Battle Stance from either other stance before Charge is in range", function()
        for _, stance in ipairs({ 2, 3 }) do
            local H = guide(10, { form = stance, distance = 35, prepull = true, autoAttack = false })
            assert.are.equal("battle_stance", immediate(H))
            H.ctl.form, H.ctl.distance.target = 1, 20
            H.Fire("UPDATE_SHAPESHIFT_FORM")
            assert.are.equal("charge", immediate(H))
        end
    end)

    it("returns to Battle with a defeated mob selected and before starting an ordinary melee pull", function()
        local H = guide(8, { form = 3, distance = 3, prepull = true, autoAttack = false })
        H.ctl.dead.target = true
        H.Fire("UNIT_FLAGS", "target")
        assert.are.equal("battle_stance", immediate(H), "previous target is dead")
        H.ctl.dead.target = false
        H.Fire("PLAYER_TARGET_CHANGED")
        assert.are.equal("battle_stance", immediate(H), "fresh target in melee")
        H.ctl.form = 1
        H.Fire("UPDATE_SHAPESHIFT_FORM")
        assert.are.equal("auto_attack", immediate(H))
    end)

    it("holds the between-pull switch when it costs Rage or the stance is disabled", function()
        local H = guide(11, { form = 3, distance = 35, prepull = true, autoAttack = false })
        assert.are_not.equal("battle_stance", immediate(H))
        H = guide(8, { form = 3, distance = 35, prepull = true, autoAttack = false })
        H.Hekili.Engine.settings.specs[H.Hekili.State.spec.id].abilities.battle_stance.disabled = true
        assert.are_not.equal("battle_stance", immediate(H))
        H = fight(38, 8, { form = 2, distance = 35, prepull = true, autoAttack = false })
        assert.is_true(H.Hekili.State.equipped.shield)
        assert.are_not.equal("battle_stance", immediate(H), "Defensive Stance with an equipped shield")
    end)

    it("keeps the leveling default out of raid, training-dummy and PvP openers", function()
        for _, options in ipairs({
            { instance = "raid", group = 10, boss = true },
            { target = "Creature-0-0-0-0-4952-000001" },
            { instance = "pvp" },
        }) do
            options.form, options.distance, options.prepull, options.autoAttack = 3, 35, true, false
            assert.are_not.equal("battle_stance", immediate(fight(60, 8, options)))
        end
    end)

    it("finishes the last ordinary enemy at the recorded Rage levels when WoW opens Execute", function()
        for _, rage in ipairs({ 15, 20, 28, 36, 41, 44, 67 }) do
            local H = guide(rage, { health = 540 })
            H.ctl.unitHealth.target = require("Game.State.helpers.fake_api").SECRET
            H.Fire("UNIT_HEALTH", "target")
            if rage == 41 then
                -- Slam is trained and the main hand just swung. Heroic Strike is already queued.
                H.Fire("PLAYER_SWING", 2.1, 0)
                H.Fire("UNIT_COMBAT", "target", "WOUND", "", 40, 1)
                H.ctl.current[11564] = true
                H.Fire("CURRENT_SPELL_CAST_CHANGED")
            end
            proc(H, 20658)
            assert.are.equal("execute", immediate(H), "Rage " .. rage)
        end
    end)

    it("offers Execute as soon as the escaping enemy returns to melee and withdraws when its window closes", function()
        local H = guide(34)
        proc(H, 20658)
        assert.are.equal("execute", immediate(H))
        H.ctl.distance.target = 12
        assert.are_not.equal("execute", immediate(H))
        H.ctl.distance.target = 3
        assert.are.equal("execute", immediate(H))
        H.ctl.usable[20658] = { false, false }
        H.Fire("SPELL_UPDATE_USABLE")
        assert.are_not.equal("execute", immediate(H))
    end)

    it("requires Rage, an allowed stance and an enabled Execute and leaves room for emergency actions", function()
        local H = guide(14)
        H.ctl.usable[20658] = { false, true } -- target in the window, insufficient Rage
        H.Fire("SPELL_UPDATE_USABLE")
        assert.are_not.equal("execute", immediate(H))
        H = guide(44, { form = 2 })
        proc(H, 20658)
        assert.are_not.equal("execute", immediate(H))
        H = guide(44)
        proc(H, 20658)
        local abilities = H.Hekili.Engine.settings.specs[H.Hekili.State.spec.id].abilities
        abilities.execute = abilities.execute or {}
        abilities.execute.disabled = true
        assert.are_not.equal("execute", immediate(H))
        H = guide(44, { form = 3 })
        proc(H, 20658)
        fixture.cast(H, true)
        assert.are.equal("pummel", immediate(H))
        H = guide(44, { health = 100, potion = true })
        proc(H, 20658)
        assert.are.equal("healing_potion", immediate(H))
    end)

    it("retains the guide's low-Rage Execute on a leveling boss and saves a large pool on a pack", function()
        for _, rage in ipairs({ 19, 20, 44 }) do
            local H = guide(rage, { instance = "party", group = 5, boss = true })
            applyTargetAura(H, 7386, 25, 5)
            proc(H, 20658)
            assert.are.equal(rage < 20, immediate(H) == "execute", "boss at " .. rage .. " Rage")
        end
        local H = guide(44)
        addMeleeEnemy(H)
        proc(H, 20658)
        assert.are_not.equal("execute", immediate(H))
    end)

    it("spends on Cleave only over 60 Rage with a second engaged enemy in melee", function()
        for _, test in ipairs({ { 60, 4, false }, { 61, 4, true }, { 61, 12, false } }) do
            local H = guide(test[1], { form = 3 })
            addMeleeEnemy(H)
            goreDrinkerActive(H)
            H.ctl.distance.nameplate1 = test[2]
            applyTargetAura(H, 6190, 30)
            cooldown(H, 1680, 10)
            assert.are.equal(test[3], immediate(H) == "cleave", "Rage " .. test[1] .. " / range " .. test[2])
        end
        local H = guide(35, { form = 3 })
        addMeleeEnemy(H)
        goreDrinkerActive(H)
        applyTargetAura(H, 6190, 30)
        assert.are.equal("whirlwind", immediate(H))
    end)

    it("spends surplus Rage ahead of generators and filler on the main box", function()
        -- Level 38, Reckless Swings learned and ready, Gore Drinker down and both weapons swinging.
        for _, rage in ipairs({ 67, 98 }) do
            local H = fight(38, rage, { dualWield = true, talents = { [1323967] = 2, [1329555] = 1 } })
            assert.are.equal("heroic_strike", immediate(H), "single at " .. rage)
            assert.are.equal(2, H.Hekili.Engine.Output.Primary.recs[1].focus)
            addMeleeEnemy(H)
            assert.are.equal("cleave", immediate(H), "pack at " .. rage)
            assert.are.equal(2, H.Hekili.Engine.Output.Primary.recs[1].focus)
        end
    end)

    it("keeps the high-Rage spender visible when WoW hides combat health", function()
        local H = fight(38, 67, {
            dualWield = true,
            health = require("Game.State.helpers.fake_api").SECRET,
            talents = { [1323967] = 2, [1329555] = 1 },
        })
        assert.are.equal("heroic_strike", immediate(H))
        local cues = H.Hekili.Engine.Output.Primary.healthCues
        for i = 1, cues.n do
            assert.are_not.equal("reckless_swings", cues[i].action, "cannot cover the spender at full health")
        end
    end)

    it("spends surplus Rage on the selected enemy when the second target cannot be Cleaved", function()
        for _, opts in ipairs({ { form = 1 }, { form = 3 } }) do
            local H = guide(67, opts)
            cooldown(H, 1680, 10)
            addMeleeEnemy(H)
            outerEnemyRange(H, 8)
            assert.are.equal("heroic_strike", immediate(H), "second enemy at seven yards")
        end
        local H = guide(67)
        addMeleeEnemy(H)
        H.Hekili.Engine.settings.specs[H.Hekili.State.spec.id].abilities.cleave.disabled = true
        assert.are.equal("heroic_strike", immediate(H), "Cleave is disabled")
        H = fight(18, 67)
        addMeleeEnemy(H)
        assert.is_false(H.Hekili.State.action.cleave.known)
        assert.are.equal("heroic_strike", immediate(H), "Cleave is untrained")
    end)

    it("keeps payable procs, Whirlwind, Bloodthirst and interrupts ahead of a surplus swing", function()
        local H = guide(98)
        proc(H, 7887)
        assert.are.equal("overpower", immediate(H))
        H = guide(98, { form = 3 })
        addMeleeEnemy(H)
        assert.are.equal("whirlwind", immediate(H))
        fixture.cast(H, true)
        assert.are.equal("pummel", immediate(H))
        H = guide(67)
        addMeleeEnemy(H)
        proc(H, 402927)
        assert.are.equal("victory_rush", immediate(H))
        H = fight(40, 98, { dualWield = true, talents = { [BLOODTHIRST] = 1, [1329555] = 1 } })
        assert.are.equal("bloodthirst", immediate(H))
    end)

    it("leaves a queued swing in place at high Rage and reserves a low pool", function()
        for _, spell in ipairs({ 11564, 7369 }) do -- Heroic Strike rank 5 and Cleave rank 2 at 38.
            local H = guide(98)
            assert.is_true(H.ctl.known[spell])
            H.ctl.current[spell] = true
            H.Fire("CURRENT_SPELL_CAST_CHANGED")
            if spell == 11564 then
                addMeleeEnemy(H) -- cannot replace a queued single-target swing with the newly available Cleave
            end
            local action = immediate(H)
            assert.is_true(action ~= "heroic_strike" and action ~= "cleave")
        end
        local H = guide(20) -- payable on either target count, but does not leave Rage for a core ability
        assert.are_not.equal("heroic_strike", immediate(H))
        addMeleeEnemy(H)
        assert.are_not.equal("cleave", immediate(H))
    end)

    it("follows a queued Heroic Strike with a trained, affordable Slam just after a main-hand swing", function()
        local function queuedAfterSwing(rage, options)
            options = options or {}
            local H = guide(rage, {
                beforeLoad = function(h)
                    h.env.GetUnitSpeed = function(unit)
                        return unit == "player" and options.moving and 7 or 0, 7, 7, 4.72
                    end
                end,
            })
            if options.untrained then
                for _, spell in ipairs({ 1240193, 1464, 8820 }) do
                    H.ctl.known[spell] = nil
                end
                H.Fire("SPELLS_CHANGED")
            end
            if options.moving then
                H.Fire("PLAYER_STARTED_MOVING")
            end
            goreDrinkerActive(H)
            applyTargetAura(H, 6190, 30)
            if rage == 67 then
                assert.are.equal("heroic_strike", immediate(H))
            else
                fixture.read(H, 0.2)
            end
            H.Fire("PLAYER_SWING", 2.1, 0)
            H.Fire("UNIT_COMBAT", "target", "WOUND", "", 40, 1)
            H.ctl.current[11564] = true
            H.Fire("CURRENT_SPELL_CAST_CHANGED")
            return H
        end
        assert.are.equal("slam", immediate(queuedAfterSwing(67)))
        assert.are_not.equal("slam", immediate(queuedAfterSwing(67, { moving = true })))
        assert.are_not.equal("slam", immediate(queuedAfterSwing(67, { untrained = true })))
        local H = queuedAfterSwing(67)
        fixture.read(H, 0.8)
        assert.are_not.equal("slam", immediate(H), "too late in the swing")
        assert.are_not.equal("slam", immediate(queuedAfterSwing(29)), "needs 15 Rage for each strike")
    end)

    it("follows a queued Cleave with Thunder Clap when switching for Whirlwind would discard Rage", function()
        local function queuedPack(rage)
            local H = guide(rage)
            addMeleeEnemy(H)
            goreDrinkerActive(H)
            applyTargetAura(H, 6190, 30)
            if rage == 67 then
                assert.are.equal("cleave", immediate(H))
            end
            H.ctl.current[7369] = true
            H.Fire("CURRENT_SPELL_CAST_CHANGED")
            return H
        end
        assert.are.equal("thunder_clap", immediate(queuedPack(67)))
        assert.are.equal("thunder_clap", immediate(queuedPack(55)), "Cleave is queued and the follow-up is affordable")
        assert.are_not.equal("thunder_clap", immediate(queuedPack(35)), "budget includes the queued Cleave")
    end)

    it("waits for Thunder Clap's slow to expire before recommending it again on an ordinary pack", function()
        local rank = 8205 -- Rank 4 at level 38 lasts 22 seconds; the spell cooldown is six.
        for _, caster in ipairs({ "player", "party1" }) do
            local H = fight(38, 50, { dualWield = true, group = caster == "party1" and 2 or 0 })
            addMeleeEnemy(H)
            applyTargetAura(H, 6190, 30) -- Demoralizing Shout is already up.
            assert.is_true(H.ctl.known[rank])
            assert.are.equal("thunder_clap", immediate(H), caster)
            if caster == "player" then
                -- The client's successful cast is the only evidence for this branch.
                H.Fire("UNIT_SPELLCAST_SENT", "player", "Sentry", "Cast-clap", rank)
                H.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-clap", rank)
            else
                H.ctl.auras.target.HARMFUL[2] = {
                    name = "Thunder Clap",
                    spellId = rank,
                    duration = 22,
                    expirationTime = H.ctl.now + 22,
                    applications = 0,
                    sourceUnit = caster,
                }
                H.Fire("UNIT_AURA", "target")
            end
            fixture.read(H, 6.2)
            local state = H.Hekili.State
            state.reset("Primary", true)
            assert.is_true(state.cooldown.thunder_clap.ready, caster)
            assert.is_true(state.debuff.thunder_clap.up, caster)
            assert.are_not.equal("thunder_clap", immediate(H), caster)

            fixture.read(H, 16)
            if caster == "party1" then
                H.ctl.auras.target.HARMFUL[2] = nil
                H.Fire("UNIT_AURA", "target")
            end
            assert.are.equal("thunder_clap", immediate(H), caster)
        end
    end)

    it("prepares Whirlwind for a confirmed enemy inside eight yards even when Cleave cannot reach it", function()
        local function outerEnemy(rage, upper, idle, single)
            local H = guide(rage)
            addMeleeEnemy(H)
            outerEnemyRange(H, upper)
            if idle then
                H.ctl.unitCombat.nameplate1 = false
                H.ctl.exists.nameplate1target, H.ctl.unitIs.nameplate1target = false, nil
            end
            H.Fire("UNIT_TARGET", "nameplate1")
            if single then
                H.Hekili:FireToggle("mode", "single")
            end
            return H
        end
        assert.are.equal("berserker_stance", immediate(outerEnemy(8, 8)))
        assert.are_not.equal("berserker_stance", immediate(outerEnemy(8, 10)))
        assert.are_not.equal("berserker_stance", immediate(outerEnemy(8, nil)))
        assert.are_not.equal("berserker_stance", immediate(outerEnemy(8, 8, true)))
        assert.are_not.equal("berserker_stance", immediate(outerEnemy(8, 8, false, true)))
        assert.are_not.equal("cleave", immediate(outerEnemy(61, 8)))
    end)

    it("requires enough remaining time for the learned Rend rank and works without the stance quest", function()
        for _, seconds in ipairs({ 17, 18, 3600 }) do
            local H = guide(25)
            H.ctl.known[2458] = nil -- Whirlwind trained, stance quest omitted.
            H.Fire("SPELLS_CHANGED")
            H.Hekili.GetTTD = function()
                return seconds
            end
            applyTargetAura(H, 6190, 30)
            assert.are.equal(seconds == 18, immediate(H) == "rend", "rank 4 on a normal mob, TTD " .. seconds)
            assert.is_false(H.Hekili.State.action.berserker_stance.known)
        end
    end)

    it("shouts at a single attacker when the measured lifetime covers two globals", function()
        for _, seconds in ipairs({ 2.9, 3, 12 }) do
            local H = guide(35)
            H.Hekili.GetTTD = function()
                return seconds
            end
            assert.are.equal(seconds >= 3, immediate(H) == "demoralizing_shout", "remaining " .. seconds)
        end
    end)

    it("can use the first Heroic Strike before Rend is learned", function()
        for _, group in ipairs({ 0, 2 }) do
            assert.are.equal("heroic_strike", fixture.read(fight(1, 15, { group = group })))
        end
    end)

    it("uses spare early Rage while Rend is active, with enough left for the next proc", function()
        local function bleeding(rage)
            local H = fight(24, rage)
            H.ctl.auras.target.HARMFUL[1] =
                { spellId = 6547, expirationTime = H.ctl.now + 15, applications = 0, sourceUnit = "player" }
            H.Fire("UNIT_AURA", "target")
            return H
        end
        assert.are.equal("heroic_strike", fixture.read(bleeding(40)))
        local H = bleeding(28)
        local first = fixture.read(H)
        assert.is_true(first ~= "heroic_strike" or H.Hekili.Engine.Output.Primary.recs[1].time > 0)
    end)

    it("spends on attacks instead of stacking Sunder on ordinary dungeon elites", function()
        local options = { instance = "party", group = 5, threat = 0, form = 3, classification = "elite" }
        local H = fight(44, 35, options)
        assert.are.equal("whirlwind", fixture.read(H))
        cooldown(H, 1680, 10)
        assert.are_not.equal("sunder_armor", fixture.read(H))
        options.form = 1
        H = fight(24, 35, options)
        applyTargetAura(H, 6547, 15)
        assert.are_not.equal("sunder_armor", fixture.read(H))
    end)

    it("spends an interrupt on an interruptible cast in the equipped stance", function()
        local H = fight(38, 15, { form = 3, instance = "party", group = 5 })
        fixture.cast(H, true)
        assert.are.equal("pummel", fixture.read(H))
        H.Hekili:FireToggle("interrupts", "off")
        assert.is_not_equal("pummel", fixture.read(H))
        H = fight(14, 15)
        fixture.cast(H, true)
        assert.are.equal("shield_bash", fixture.read(H))
        H = fight(14, 15, { noShield = true })
        fixture.cast(H, true)
        assert.is_not_equal("shield_bash", fixture.read(H))
    end)

    it("prepares Pummel from Battle only when both presses fit a measured interrupt window", function()
        local SECRET = require("Game.State.helpers.fake_api").SECRET
        local function castFromBattle(seconds, rage, shield, interruptible)
            local H = fight(38, rage, { dualWield = not shield })
            if seconds then
                local api = H.ns.VirtualStateInternal.api
                local originalCast = api.UnitCastingInfo
                local start = H.ctl.now * 1000
                local finish = rawequal(seconds, SECRET) and SECRET or start + seconds * 1000
                api.UnitCastingInfo = function(unit)
                    if unit == "target" then
                        return "Casting", nil, nil, start, finish, nil, nil, not interruptible, SECRET, 77
                    end
                    return originalCast(unit)
                end
            end
            fixture.cast(H, interruptible)
            return H
        end
        local H = castFromBattle(4, 10, false, true)
        assert.are.equal("berserker_stance", immediate(H))
        H.ctl.form = 3
        H.Fire("UPDATE_SHAPESHIFT_FORM")
        assert.are.equal("pummel", immediate(H))
        assert.are.equal("shield_bash", immediate(castFromBattle(4, 10, true, true)))
        assert.are_not.equal("berserker_stance", immediate(castFromBattle(1, 10, false, true)))
        assert.are_not.equal("berserker_stance", immediate(castFromBattle(SECRET, 10, false, true)))
        assert.are_not.equal("berserker_stance", immediate(castFromBattle(nil, 10, false, true)))
        assert.are_not.equal("berserker_stance", immediate(castFromBattle(4, 9, false, true)))
        assert.are_not.equal("berserker_stance", immediate(castFromBattle(4, 10, false, false)))

        H = castFromBattle(4, 10, false, true)
        H.Hekili.DB.profile.toggles.interrupts.separate = true
        assert.is_true(H.Hekili.Engine.Subscribe("Interrupts", function() end))
        assert.are_not.equal("berserker_stance", immediate(H))
        local interrupts = H.Hekili.Engine.Output.Interrupts
        assert.is_true(interrupts.count > 0)
        assert.are.equal("berserker_stance", interrupts.recs[1].actionName)
        H.ctl.form = 3
        H.Fire("UPDATE_SHAPESHIFT_FORM")
        assert.are_not.equal("pummel", immediate(H))
        assert.are.equal("pummel", interrupts.recs[1].actionName)
    end)

    it("uses direct damage before armor stacks against an engaged hostile player", function()
        local H = fight(40, 35, { form = 1, instance = "pvp", talents = { [BLOODTHIRST] = 1 } })
        H.ctl.isPlayer.target = true
        H.ctl.known[BLOODTHIRST] = true
        H.Fire("SPELLS_CHANGED")
        H.Fire("PLAYER_TARGET_CHANGED")
        assert.are.equal("bloodthirst", fixture.read(H))
        H.ctl.usable[20660] = { true, false }
        H.Fire("SPELL_UPDATE_USABLE")
        assert.are.equal("execute", fixture.read(H))
    end)

    it("uses an affordable early pack attack and keeps the shield interrupt available", function()
        local H = fight(24, 50, { group = 5, instance = "party", threat = 0 })
        addMeleeEnemy(H)
        assert.are.equal("thunder_clap", fixture.read(H))
        fixture.cast(H, true)
        assert.are.equal("shield_bash", fixture.read(H))
        H = fight(24, 61, { group = 5, instance = "party", threat = 0 })
        addMeleeEnemy(H)
        assert.are.equal("cleave", fixture.read(H))
        H.ctl.distance.nameplate1 = 40
        assert.is_not_equal("cleave", fixture.read(H))
    end)

    it("offers a learned damage action at every level on an ordinary engaged target", function()
        for level = 1, 60 do
            local H = fight(level, 35, { form = level < 36 and 1 or 3, instance = "party", group = 5, threat = 0 })
            local action = fixture.read(H, 0.2)
            assert.is_not_nil(action, "level " .. level)
            assert.is_true(H.Hekili.State:IsKnown(action), action .. " at level " .. level)
            assert.are_not.equal("auto_attack", action, "already autoattacking at level " .. level)
            if level < 4 then
                assert.are.equal("heroic_strike", action)
            end
        end
    end)
end)

describe("the Fury world's off hand", function()
    local gate = require("Forever.helpers.fury_gate")

    it("learns talent attacks only from its allocated points", function()
        local function known(c, id)
            for _, learned in ipairs(c.known) do
                if learned == id then
                    return true
                end
            end
            return false
        end
        for _, level in ipairs({ 10, 24, 40, 60 }) do
            local c = gate.content(level).character()
            assert.is_false(known(c, 1310222), "the Fury build has no Spearing Strike")
            assert.are.equal(c.talents[1329555] ~= nil, known(c, 1329555))
        end
    end)

    it("pays Dual Wield Specialization by the character's rank", function()
        local ww = require("Forever.helpers.warrior_world")
        local function offHand(level)
            local C = gate.content(level)
            return C.gain(1, 2, 0, "HIT", C.character())
        end
        -- both cuts carry Unbridled Wrath 5/5: a proc's 1 rage on top (the roll stubbed to a proc)
        ww.wrng = {
            chance = function()
                return true
            end,
        }
        assert.is_near(1.73 * 1.5 + 1, offHand(24), 1e-9) -- the L24 cut stops short of the talent
        assert.is_near(1.73 * 1.5 * 1.5 + 1, offHand(60), 1e-9)
        ww.wrng = nil
    end)
end)

-- FURY-WEAPONS (ledger L2131): the world's swing periods are the a4bb log's first main-hand and off-hand pairs under
-- Flurry: the queued Heroic Strike's first two swings (0.05, 2.16: 2.11 s) and the first two Tag 15 white swings
-- (0.75, 1.88: 1.13 s, the Flurry Axe, base 1.5 s).
describe("the Fury world's weapons", function()
    it("swing at the a4bb log's first Flurry periods", function()
        local mh, oh = {}, {}
        for line in io.lines("tests/Forever/wowsims/warrior_fury.log") do
            local t, what = line:match("^%[([%d.]+)%] %[Fury %(#1%)%] Casting {(.-)}")
            if what == "SpellID: 11567, Tag: 1" then
                mh[#mh + 1] = tonumber(t)
            elseif what == "OtherID: 3, Tag: 15" then
                oh[#oh + 1] = tonumber(t)
            end
        end
        local fury = require("Forever.helpers.warrior_world").Fury
        local w = fury.WORLD.weapons
        assert.is_near(mh[2] - mh[1], w[1][3], 0.02)
        assert.is_near(oh[2] - oh[1], w[2][3], 0.02)
        assert.are.same({ w[1][3], w[2][3] }, fury.character().speed)
    end)
end)

-- FURY-WEAPONS fix round 1: a swing pays rage by the weapon's BASE speed (main hand 2.8 s, off hand 1.5 s), not by the
-- Flurry period it lands at: the a4bb log's first crits, Tag 14 "Gained 19.376 rage" and Tag 15 "Gained 7.785 rage".
describe("the Fury world's swing rage", function()
    it("pays the log's crit amounts", function()
        local ww = require("Forever.helpers.warrior_world")
        local gate = require("Forever.helpers.fury_gate")
        local C = gate.content(60)
        ww.wrng = {
            chance = function()
                return false
            end,
        }
        assert.is_near(19.376, C.gain(1, 1, 0, "CRITICAL", C.character()), 0.001)
        assert.is_near(7.785, C.gain(1, 2, 0, "CRITICAL", C.character()), 0.001)
        ww.wrng = nil
    end)
end)

-- FURY-WEAPONS fix round 2: the Fury world tells the addon what it prices by. The client's attack speeds are the Flurry
-- periods (2.11 / 1.13 s) and its melee haste the Flurry's, so the addon's own base read (swingBase = speed x (1 +
-- haste)) is the weapons' base speed the world pays by (2.8 / 1.5), never above it (lo stays a floor).
describe("the Fury world's reads", function()
    it("gives the addon base 2.8 / 1.5 at periods 2.11 / 1.13", function()
        local H = headless.new({ character = ww.Fury.character(), pack = "Fury (wowsims.com)" })
        assert.are.same({}, H.loadErrors)
        assert(headless.cycle(H, H.ctl.now + 0.2))
        local main, off = H.api.UnitAttackSpeed("player")
        assert.are.same({ 2.11, 1.13 }, { main, off })
        local st = H.Hekili.State
        for hand, price in ipairs({ 2.8, 1.5 }) do
            assert.is_near(price, st.swingBase(hand), 0.01)
            assert.is_true(st.swingBase(hand) <= price)
            assert.is_near(price, H.ns.VirtualState.SwingBase(hand), 0.01) -- the belief's own base read
        end
    end)
end)
