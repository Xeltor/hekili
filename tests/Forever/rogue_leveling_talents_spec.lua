local fixture = require("Forever.helpers.rogue_pve")
local rogue, pick = fixture.rogue, fixture.pick

local function health(H, current)
    H.ctl.unitHealth.target = current
    H.ctl.unitHealthMax.target = 1000
    H.Fire("UNIT_HEALTH", "target")
end

describe("Rogue leveling finishers and learned talents", function()
    for _, spec in ipairs({ "Assassination", "Combat", "Subtlety" }) do
        it(spec .. " spends three points on a dying target, with a self-buff for the next pull", function()
            local H = rogue(spec, 12, { points = 3 })
            health(H, 200)
            assert.are.equal("eviscerate", pick(H).actionName)

            for _, o in ipairs({ { add = 3 }, { settings = { pve_continuous_combat = true } } }) do
                o.points = 3
                H = rogue(spec, 12, o)
                health(H, 200)
                assert.are.equal("slice_and_dice", pick(H).actionName)
            end
        end)
    end

    it("waits for three points, positive evidence of a dying target, and a reachable enemy", function()
        for _, entry in ipairs({
            { hp = 200, points = 2 },
            { hp = 700, points = 3 },
            { hp = fixture.SECRET, points = 3 },
            { hp = 200, points = 3, kind = "elite" },
            { hp = 200, points = 3, kind = fixture.SECRET },
            { hp = 200, points = 3, distance = 20 },
        }) do
            local H = rogue("Combat", 12, entry)
            health(H, entry.hp)
            assert.is_not_equal("eviscerate", pick(H).actionName)
        end
    end)

    it("accepts a narrow upper bound when target health is hidden", function()
        local H = rogue("Assassination", 12, { points = 3 })
        health(H, fixture.SECRET)
        local bound = H.ns.VirtualStateInternal.th
        bound.lo0, bound.est0, bound.hi0 = 0, 0.15, 1
        assert.are.equal("sinister_strike", pick(H).actionName)
        bound.hi0 = 0.2
        assert.are.equal("eviscerate", pick(H).actionName)
    end)

    it("uses the six-second lifetime cutoff on dungeon elites", function()
        for _, seconds in ipairs({ 6, 15, 3600 }) do
            local H = rogue("Subtlety", 30, {
                kind = "elite",
                group = 5,
                threat = 0,
                instance = "party",
                points = 5,
                spells = { 16511 },
                talents = { [16511] = 1 },
            })
            H.Hekili.GetTTD = function()
                return seconds
            end
            assert.are.equal(seconds == 6 and "eviscerate" or "rupture", pick(H).actionName)
        end
    end)

    it("uses an empowered Ambush on a short pull with a dagger and a legal approach", function()
        local o = { daggers = true, prepull = true, stealthed = true, talents = { [14079] = 3 } }
        assert.are.equal("ambush", pick(rogue("Assassination", 35, o)).actionName)
        o.talents, o.buffs = nil, { [14143] = 5 }
        assert.are.equal("ambush", pick(rogue("Combat", 35, o)).actionName)
        o.buffs = nil
        assert.are.equal("cheap_shot", pick(rogue("Combat", 35, o)).actionName)
        o.buffs, o.daggers = { [14143] = 5 }, false
        assert.are.equal("cheap_shot", pick(rogue("Combat", 35, o)).actionName)
    end)

    it("leaves room for the extra point from a talented Backstab only while it is usable", function()
        local o = { daggers = true, group = 5, threat = 0, talents = { [1224716] = 3 }, points = 4 }
        assert.are.equal("eviscerate", pick(rogue("Combat", 25, o)).actionName)
        o.daggers = false
        assert.are.equal("sinister_strike", pick(rogue("Combat", 25, o)).actionName)
        o.daggers, o.group, o.threat = true, nil, nil
        assert.are.equal("sinister_strike", pick(rogue("Combat", 25, o)).actionName)
        o.group, o.threat, o.talents = 5, 0, nil
        assert.are.equal("sinister_strike", pick(rogue("Combat", 25, o)).actionName)
    end)

    it("follows enabled builders after disabling or re-enabling a trained strike", function()
        local function choose(H, key, disabled)
            H.Hekili.Engine.settings.specs[H.Hekili.State.spec.id].abilities[key].disabled = disabled
            H.Hekili:SettingsChanged()
            return pick(H).actionName
        end
        local H = rogue("Subtlety", 60, {
            spells = { 16511, 1310707 },
            talents = { [16511] = 1, [1310707] = 1 },
            daggers = true,
            points = 4,
        })
        assert.are.equal("hemorrhage", pick(H).actionName)
        assert.are.equal("eviscerate", choose(H, "hemorrhage", true))
        assert.are.equal("sinister_strike", choose(H, "mutilate", true))
        assert.are.equal("hemorrhage", choose(H, "hemorrhage", false))

        H = rogue("Assassination", 40, {
            spells = { 1310707 },
            talents = { [1310707] = 1, [1224716] = 3 },
            daggers = true,
            group = 5,
            threat = 0,
            points = 4,
        })
        assert.are.equal("eviscerate", choose(H, "mutilate", true)) -- Backstab can still award two.
        assert.are.equal("sinister_strike", choose(H, "backstab", true))
    end)

    it("pools for the selected builder when another trained strike is cheaper", function()
        local H = rogue("Assassination", 60, {
            spells = { 16511, 1310707 },
            talents = { [16511] = 1, [1310707] = 1 },
            daggers = true,
            energy = 45,
        })
        H.Hekili.Engine.settings.specs[H.Hekili.State.spec.id].abilities.shank.disabled = true
        H.Hekili:SettingsChanged()
        local rec = pick(H)
        assert.are.equal("mutilate", rec.actionName)
        assert.is_true(rec.time > 0)
    end)

    it("falls back in a boss fight with a trained but disabled signature builder", function()
        for _, case in ipairs({
            { pack = "Assassination", spell = 1310707, action = "mutilate" },
            { pack = "Subtlety", spell = 16511, action = "hemorrhage" },
        }) do
            local H = rogue(case.pack, 60, {
                spells = { case.spell },
                talents = { [case.spell] = 1 },
                daggers = true,
                instance = "raid",
                boss = true,
                snd = true,
                points = 4,
            })
            H.ctl.auras.target.HARMFUL[1] = { spellId = 1943, expirationTime = H.ctl.now + 12, applications = 0 }
            H.Fire("UNIT_AURA", "target")
            H.Hekili.Engine.settings.specs[H.Hekili.State.spec.id].abilities[case.action].disabled = true
            H.Hekili:SettingsChanged()
            assert.are.equal("sinister_strike", pick(H).actionName, case.pack)
        end
    end)

    it("uses Flawless Execution for excess points after upkeep on a durable target", function()
        local o = { points = 5, kind = "elite", snd = true, talents = { [1310711] = 1 } }
        assert.are.equal("eviscerate", pick(rogue("Combat", 45, o)).actionName)
        o.talents = nil
        assert.are.equal("rupture", pick(rogue("Combat", 45, o)).actionName)
    end)

    it("uses a trained off-tree Riposte only during the observed parry window", function()
        local H = rogue("Assassination", 40, { spells = { 14251 }, talents = { [14251] = 1 } })
        for _, available in ipairs({ false, true, false }) do
            H.ctl.usable[14251] = { available, false }
            H.Fire("SPELL_UPDATE_USABLE")
            assert.are.equal(available and "riposte" or "sinister_strike", pick(H).actionName)
        end
    end)

    it("uses an off-tree Blade Flurry only with a second engaged melee target", function()
        local o = { spells = { 13877 }, talents = { [13877] = 1 }, group = 5, threat = 0, instance = "party" }
        for _, distance in ipairs({ 3, 12 }) do
            o.add = distance
            local H = rogue("Assassination", 50, o)
            H.Hekili:FireToggle("cooldowns", "on")
            assert.are.equal(distance == 3 and "blade_flurry" or "sinister_strike", pick(H).actionName)
        end
    end)

    it("follows a mixed build's trained builder and falls back after a weapon swap", function()
        local o = { spells = { 16511 }, talents = { [16511] = 1 } }
        assert.are.equal("hemorrhage", pick(rogue("Combat", 45, o)).actionName)
        o.spells, o.talents, o.daggers = { 1310707 }, { [1310707] = 1 }, true
        assert.are.equal("mutilate", pick(rogue("Subtlety", 45, o)).actionName)
        o.singleWeapon = true
        assert.are.equal("sinister_strike", pick(rogue("Subtlety", 45, o)).actionName)
    end)
end)
