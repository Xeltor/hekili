local fixture = require("Forever.helpers.rogue_pve")
local rogue, pick, SECRET = fixture.rogue, fixture.pick, fixture.SECRET

describe("Rogue player combat and raid pulls", function()
    it("uses learned builders and direct finishers against players in world PvP, battlegrounds and arenas", function()
        for _, instance in ipairs({ "none", "pvp", "arena" }) do
            local o = { instance = instance, playerTarget = true }
            assert.are.equal("sinister_strike", pick(rogue("Combat", 6, o)).actionName, instance)
            o.daggers, o.spells = true, { 1310707 }
            assert.are.equal("mutilate", pick(rogue("Assassination", 40, o)).actionName, instance)
            o.points = 4
            assert.are.equal("eviscerate", pick(rogue("Assassination", 40, o)).actionName, instance)
            o.points, o.spells = 0, { 16511 }
            assert.are.equal("hemorrhage", pick(rogue("Subtlety", 30, o)).actionName, instance)
        end
    end)

    it("opens from Stealth on a close opponent and holds ordinary damage on an idle or unreachable one", function()
        local o = { instance = "pvp", playerTarget = true, prepull = true, daggers = true, stealthed = true }
        assert.are.equal("ambush", pick(rogue("Subtlety", 18, o)).actionName)
        o.group, o.daggers = 5, false
        assert.are.equal("cheap_shot", pick(rogue("Subtlety", 26, o)).actionName)
        o.distance = 20
        assert.is_nil(pick(rogue("Subtlety", 18, o)).actionName)
        for _, distance in ipairs({ 20, SECRET }) do
            o.prepull, o.stealthed, o.cast, o.distance = false, false, true, distance
            assert.is_nil(pick(rogue("Combat", 30, o)).actionName)
        end
        o.distance, o.idleTarget = 3, true
        assert.is_nil(pick(rogue("Combat", 30, o)).actionName)
        o.idleTarget, o.cast, o.playerTarget = false, false, SECRET
        assert.is_nil(pick(rogue("Combat", 30, o)).actionName)
    end)

    it("interrupts a player's observed cast with Kick or an eligible Kidney Shot", function()
        local o = { instance = "arena", playerTarget = true, cast = true, points = 3 }
        assert.are.equal("kick", pick(rogue("Combat", 30, o)).actionName)
        o.noKick = true
        o.boss = true -- A higher-level player may display a skull.
        local H = rogue("Combat", 30, o)
        assert.are.equal("kidney_shot", pick(H).actionName)
        H.Hekili:FireToggle("interrupts", "off")
        assert.are.equal("sinister_strike", pick(H).actionName)
        o.points = 1
        assert.is_not_equal("kidney_shot", pick(rogue("Combat", 30, o)).actionName)
    end)

    it("preserves observed Sap, Gouge and Blind until the aura expires or the target changes", function()
        for _, case in ipairs({ { "pvp", true, 1324482 }, { "party", false, 1324481 }, { "raid", false, 1324477 } }) do
            local H = rogue("Combat", 20, { instance = case[1], playerTarget = case[2], threat = 0, cast = true })
            H.ctl.auras.target.HARMFUL[1] = {
                spellId = case[3],
                expirationTime = H.ctl.now + 20,
                duration = 20,
                applications = 1,
                sourceUnit = "player",
            }
            H.Fire("UNIT_AURA", "target")
            assert.is_nil(pick(H).actionName, case[1])
            H.ctl.stealthed = true
            H.Fire("UPDATE_STEALTH")
            assert.is_nil(pick(H).actionName, case[1] .. " while stealthed")
            H.ctl.stealthed = false
            H.Fire("UPDATE_STEALTH")
            H.ctl.auras.target.HARMFUL[1] = nil
            H.ctl.guid.target = case[2] and "Player-1-00000002" or "Creature-0-0-0-0-12-2"
            H.Fire("PLAYER_TARGET_CHANGED")
            H.Hekili:FireToggle("interrupts", "off")
            assert.are.equal("sinister_strike", pick(H).actionName, case[1])
        end
    end)

    it("keeps attacking through a Cheap Shot and holds paid stuns while it lasts", function()
        local H = rogue("Combat", 30, { instance = "pvp", playerTarget = true, points = 3, cast = true, noKick = true })
        H.ctl.auras.target.HARMFUL[1] = {
            spellId = 1833,
            expirationTime = H.ctl.now + 4,
            duration = 4,
            applications = 1,
            sourceUnit = "player",
        }
        H.Fire("UNIT_AURA", "target")
        assert.are.equal("sinister_strike", pick(H).actionName)
    end)

    it("uses the Evasion health setting only under incoming player melee pressure", function()
        local H = rogue("Combat", 20, {
            instance = "arena",
            playerTarget = true,
            defensives = true,
            health = SECRET,
            settings = { evasion_health = 37 },
        })
        local function read()
            local rec = pick(H)
            local cues = H.Hekili.Engine.Output.Primary.healthCues
            for i = 1, cues.n do
                if cues[i].action == "evasion" then
                    return rec.actionName, cues[i].percent
                end
            end
            return rec.actionName
        end
        local action, percent = read()
        assert.are_not.equal("evasion", action)
        assert.are.equal(37, percent)
        H.ctl.unitHealth.player = 370
        H.Fire("UNIT_HEALTH", "player")
        assert.are.equal("evasion", read())
        H.ctl.unitHealth.player = 380
        H.Fire("UNIT_HEALTH", "player")
        assert.are_not.equal("evasion", read())
        H.ctl.unitHealth.player = 200
        H.Fire("UNIT_HEALTH", "player")
        local function quiet()
            local key, threshold = read()
            assert.are_not.equal("evasion", key)
            assert.is_nil(threshold)
        end
        H.ctl.distance.target = 15
        quiet()
        H.ctl.distance.target, H.ctl.unitIs.targettarget = 3, "party1"
        quiet()
        H.ctl.unitIs.targettarget, H.ctl.friendly.target = "player", true
        H.Fire("PLAYER_TARGET_CHANGED")
        quiet()
        H.ctl.friendly.target = false
        H.Fire("PLAYER_TARGET_CHANGED")
        H.Hekili:FireToggle("interrupts", "off")
        H.Fire("UNIT_SPELLCAST_CHANNEL_START", "target", SECRET, SECRET, 77)
        quiet()
        H.Fire("UNIT_SPELLCAST_CHANNEL_STOP", "target", SECRET, SECRET, 77)
        H.ctl.auras.target.HARMFUL[1] = { spellId = 1833, expirationTime = H.ctl.now + 4, applications = 1 }
        H.Fire("UNIT_AURA", "target")
        quiet()
        H.ctl.auras.target.HARMFUL[1] = nil
        H.Fire("UNIT_AURA", "target")
        H.Hekili:FireToggle("defensives", "off")
        quiet()
    end)

    it("holds prepull cooldowns on idle raid trash and hostile players when Stealth is cooling", function()
        for _, case in ipairs({ { "raid", false }, { "none", true }, { "arena", true } }) do
            local H = rogue("Subtlety", 60, {
                instance = case[1],
                playerTarget = case[2],
                prepull = true,
                spells = { 13877, 14183 },
            })
            H.ctl.usable[1787] = { true, false }
            H.ctl.cooldown[1787] = { isActive = true, isOnGCD = false, startTime = H.ctl.now, duration = 10 }
            H.Fire("SPELL_UPDATE_COOLDOWN")
            H.Hekili:FireToggle("cooldowns", "on")
            assert.is_nil(pick(H).actionName, case[1])
        end
    end)

    it("uses outdoor finishers in raid groups and requires engagement for instance trash", function()
        local H = rogue("Combat", 60, { group = 10, threat = 0, points = 5 })
        H.ctl.raid = true
        H.Fire("GROUP_ROSTER_UPDATE")
        assert.are.equal("eviscerate", pick(H).actionName)
        for _, instance in ipairs({ "raid", "pvp", "arena" }) do
            local o = { instance = instance, idleTarget = true, spells = { 13877 }, group = 10 }
            H = rogue("Combat", 60, o)
            H.Hekili:FireToggle("cooldowns", "on")
            assert.is_nil(pick(H).actionName, instance)
            H.ctl.unitCombat.target, H.ctl.threat.target = true, 0
            H.Fire("PLAYER_TARGET_CHANGED")
            assert.is_not_nil(pick(H).actionName, instance)
        end
    end)
end)
