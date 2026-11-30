-- tests/Forever/loop_warrior_protection_spec.lua: the Protection (wowsims.com) 20-fight gate at level 60 (#loop; gap
-- CI; helpers/protection_gate.lua), its own file so it runs in its own process beside the Arms and Fury gates. Its
-- M.FLICKER label is "Warrior Protection" (the Paladin's is "Protection").
local loop = require("Game.harness.loop")
local pack_gate = require("Forever.helpers.pack_gate")
local pg = require("Forever.helpers.protection_gate")

describe("the Protection Warrior oracle's inputs", function()
    for _, arm in ipairs({ "default", "shipped" }) do
        it("shares the arm's player health evidence and reads exact Rage in " .. arm, function()
            local L = loop.new(pg.solo())
            local sameBand, exactRage = false, false
            loop.fight(L, 1, {
                arm = arm,
                duration = 12,
                on = function(run, steps, t)
                    if not steps[2] or t < loop.PULL then
                        return
                    end
                    local mine, oracle = steps[1].H, steps[2].H
                    local A, B = mine.ns.Facade, oracle.ns.Facade
                    assert.is_nil(A.PlayerHealthFraction())
                    assert.is_nil(B.PlayerHealthFraction())
                    assert.are.equal(A.Known(A.KNOWN_HEALTH), B.Known(B.KNOWN_HEALTH))
                    if B.Known(B.KNOWN_HEALTH) then
                        local a = mine.ns.VirtualState.Health("player", mine.ctl.now)
                        local b = oracle.ns.VirtualState.Health("player", oracle.ctl.now)
                        assert.are.same({ a.lo, a.hi }, { b.lo, b.hi })
                        sameBand = sameBand or b.hi < 1
                    end
                    assert.are.equal(oracle.api.UnitHealth("target"), B.UnitHealth("target"))
                    local rage = oracle.api.UnitPower("player", 1)
                    if rage == run.preTruth and rage > 0 then
                        assert.are.equal(rage, B.UnitPower("player", 1))
                        exactRage = true
                    end
                end,
            })
            assert.are.equal(arm == "shipped", sameBand)
            assert.is_true(exactRage)
        end)
    end
end)

describe("the headless Protection gates, 20 fights #loop", function()
    it(
        "Protection solo, level 60, one mob, 20 fights of up to 3 minutes: the first icon against the oracle's",
        function()
            local r, line = pack_gate.solo("Warrior Protection", pg.solo(), 20)
            assert.is_true(r.focus > 0, "no flagged line ran: " .. line)
        end
    )
end)
