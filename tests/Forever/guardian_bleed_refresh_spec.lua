local feral = require("Forever.helpers.feral_pve")
local headless = require("Game.harness.headless")
local SECRET = require("Game.State.helpers.fake_api").SECRET
local LACERATE = 1328616

local function bleed(c, seconds)
    return {
        spellId = LACERATE,
        name = "Lacerate",
        sourceUnit = "player",
        applications = 3,
        duration = 15,
        expirationTime = c.now + seconds,
    }
end

local function pull(spec, adjust, rage)
    return feral.druid({
        spec = spec,
        level = 44,
        form = "bear_form",
        instance = "party",
        group = 5,
        role = "TANK",
        known = { 5487, 779, LACERATE, 407995 },
        swaps = true,
        combat = true,
        plate = true,
        rage = rage or 40,
        setup = function(H, c)
            c.classification = "elite"
            c.exists.nameplate1target = true
            c.exists.nameplate2, c.guid.nameplate2, c.distance.nameplate2 = true, c.guid.target, 3
            c.unitCombat.nameplate2, c.threat.nameplate2, c.level.nameplate2 = true, 3, 44
            c.unitIs.target, c.unitIs.nameplate2 = "nameplate2", "target"
            c.exists.nameplate2target, c.unitIs.nameplate2target = true, "player"
            H.Fire("NAME_PLATE_UNIT_ADDED", "nameplate2")
            c.auras.target.HARMFUL = { bleed(c, 12) }
            c.auras.nameplate2 = { HELPFUL = {}, HARMFUL = { bleed(c, 12) } }
            c.auras.nameplate1 = { HELPFUL = {}, HARMFUL = { bleed(c, 2.8) } }
            H.ns.getNumberTargets = function()
                return 2, 2
            end
            if adjust then
                adjust(H, c)
            end
            H.Fire("UNIT_AURA", "target")
        end,
    })
end

describe("Bear refreshing Lacerate on another held dungeon elite", function()
    for _, spec in ipairs({ "Guardian", "Feral" }) do
        it("switches and refreshes its own expiring stack in " .. spec, function()
            local pick, out, H = pull(spec)
            assert.are.equal("recover_threat", pick)
            assert.are.equal("cycle", out.recs[1].indicator)
            H.Hekili.Engine.TargetSwapShown("Primary", out.recs[1])
            local c = H.ctl
            c.guid.target, c.unitIs.target, c.unitIs.nameplate1 = c.guid.nameplate1, "nameplate1", "target"
            c.unitIs.nameplate2 = nil
            c.auras.target.HARMFUL = c.auras.nameplate1.HARMFUL
            H.Fire("PLAYER_TARGET_CHANGED")
            H.Fire("UNIT_AURA", "target")
            assert(headless.cycle(H, c.now + 0.2))
            assert.are.equal("lacerate", out.recs[1].actionName)
            assert.are_not.equal("cycle", out.recs[1].indicator)
            assert.are.same({}, H.errors)
        end)
    end

    it("keeps the selected stack when both are due and leaves an unrefreshable stack alone", function()
        local pick = pull("Guardian", function(_, c)
            c.auras.target.HARMFUL = { bleed(c, 2.8) }
        end)
        assert.are.equal("lacerate", pick)
        pick = pull("Guardian", function(_, c)
            c.threat.target, c.threat.nameplate2 = 2, 2
        end)
        assert.are.equal("primal_bite", pick)
        for _, reason in ipairs({ "early", "expired", "hidden expiry", "other Druid", "controlled", "dying", "blocked" }) do
            pick = pull("Guardian", function(H, c)
                local a = c.auras.nameplate1.HARMFUL[1]
                if reason == "early" then
                    a.expirationTime = c.now + 10
                elseif reason == "expired" then
                    a.expirationTime = c.now + 1
                elseif reason == "hidden expiry" then
                    a.expirationTime = SECRET
                elseif reason == "other Druid" then
                    a.sourceUnit = "party1"
                elseif reason == "controlled" then
                    c.auras.nameplate1.HARMFUL[2] = { spellId = 118, sourceUnit = "party2" }
                elseif reason == "dying" then
                    c.unitHealth.nameplate1, c.unitHealthMax.nameplate1 = 200, 1000
                else
                    local blocked = H.ns.Facade.DebuffBlocked
                    H.ns.Facade.DebuffBlocked = function(key, now, guid)
                        return key == "lacerate" and guid == c.guid.nameplate1 or blocked(key, now, guid)
                    end
                end
            end)
            assert.are_not.equal("recover_threat", pick, reason)
        end
        assert.are_not.equal("recover_threat", (pull("Guardian", nil, 5)), "cannot afford Lacerate")
    end)
end)
