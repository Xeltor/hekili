local fixture = require("Forever.helpers.protection_leveling")

local function fight(rage, options)
    options = options or {}
    local H = fixture.warrior(options.bloodthirst and 40 or 38, rage, {
        pack = "Fury (wowsims.com)",
        classification = "normal",
        form = 1,
        dualWield = true,
        talents = options.bloodthirst and { [23881] = 1 } or {},
    })
    H.Hekili.GetTTD = function()
        return 40
    end
    local ctl = H.ctl
    local harmful = ctl.auras.target.HARMFUL
    harmful[1] = { spellId = 6190, expirationTime = ctl.now + 20, duration = 45, sourceUnit = "player" }
    harmful[2] =
        { spellId = 6548, expirationTime = ctl.now + (options.rendRemains or 14), duration = 18, sourceUnit = "player" }
    H.Fire("UNIT_AURA", "target")
    if not options.slamReady then
        -- The kit uses a base spell ID; the client answers for the trained rank.
        for _, id in ipairs({ 1240193, 1464, 8820 }) do
            ctl.cooldown[id] = { isActive = true, isOnGCD = false, startTime = ctl.now, duration = 12 }
        end
    end
    if options.bloodthirst then
        ctl.cooldown[23881] = { isActive = true, isOnGCD = false, startTime = ctl.now, duration = 1.3 }
    end
    H.Fire("SPELL_UPDATE_COOLDOWN")
    if options.slamReady then
        H.Fire("PLAYER_SWING", 2.1, 0)
        H.Fire("UNIT_COMBAT", "target", "WOUND", "", 40, 1)
    end
    if options.queued then
        ctl.current[11564] = true
        H.Fire("CURRENT_SPELL_CAST_CHANGED")
    end
    return H
end

local function immediate(H)
    local action = fixture.read(H, 0.2)
    local first = H.Hekili.Engine.Output.Primary.recs[1]
    return first and first.time == 0 and action or nil
end

describe("Fury's Rage budget between procs on a sustained leveling pull", function()
    it("queues Heroic Strike at 30 Rage with a healthy Rend, preserving a swing and an Overpower", function()
        assert.are.equal("heroic_strike", immediate(fight(30)))
        assert.are_not.equal("heroic_strike", immediate(fight(26)))
    end)

    it("saves the next Rend or Bloodthirst cost when its next use is close", function()
        assert.are_not.equal("heroic_strike", immediate(fight(30, { rendRemains = 1.2 })))
        assert.are_not.equal("heroic_strike", immediate(fight(44, { bloodthirst = true })))
    end)

    it("pays for Slam after a main-hand hit without budgeting another lost white swing", function()
        assert.are.equal("slam", immediate(fight(22, { slamReady = true })))
        assert.are.equal("slam", immediate(fight(36, { queued = true, slamReady = true })))
        assert.are_not.equal("slam", immediate(fight(29, { queued = true, slamReady = true })))
    end)
end)
