local fixture = require("Forever.helpers.protection_leveling")
local SECRET = require("Game.State.helpers.fake_api").SECRET

local function pull(playerHealth, talents, rage, level)
    return fixture.warrior(level or 40, rage or 45, {
        form = 2,
        talents = talents,
        health = playerHealth,
        noBattleShout = true,
        classification = "normal",
        group = 5,
        instance = "party",
        threat = 3,
    })
end

local function targetHealth(H, current)
    H.ctl.unitHealth.target = current
    H.ctl.unitHealthMax.target = 1000
    H.Fire("UNIT_HEALTH", "target")
end

local function expectNow(H, action)
    assert.are.equal(action, fixture.read(H, 0.2))
    assert.is_true(H.Hekili.Engine.Output.Primary.recs[1].time <= 0.05)
end

describe("Protection finishing a controlled melee enemy in Defensive Stance", function()
    local shieldSlam = { [23922] = 1 }

    it("finishes a dying enemy with Shield Slam before a fresh Block or missing shouts", function()
        local H = pull(1000, shieldSlam)
        targetHealth(H, 200)
        expectNow(H, "shield_slam")
        assert.is_true(H.Hekili.State.buff.defensive_stance.up)
    end)

    it("requires a low upper health bound when the target's current health is hidden", function()
        for _, upper in ipairs({ 0.2, 1 }) do
            local H = pull(1000, shieldSlam)
            targetHealth(H, SECRET)
            -- A low estimate alone cannot establish that the target is dying.
            local belief = H.ns.VirtualStateInternal.th
            belief.lo0, belief.est0, belief.hi0 = 0, 0.1, upper
            assert.are.same({ upper, false }, { H.ns.Facade.TargetHealthUpperFraction() })
            expectNow(H, upper == 0.2 and "shield_slam" or "shield_block")
        end
    end)

    it("can Block against a dying melee enemy when the Warrior is wounded", function()
        local H = pull(500, shieldSlam)
        targetHealth(H, 150)
        expectNow(H, "shield_block")
    end)

    it("interrupts a dying enemy before spending Rage on a finisher", function()
        local H = pull(1000, shieldSlam)
        targetHealth(H, 150)
        fixture.cast(H, true)
        expectNow(H, "shield_bash")
    end)

    it("uses a capped Heroic Strike before routine upkeep without Shield Slam", function()
        local H = pull(1000, {}, 100, 28)
        targetHealth(H, 150)
        expectNow(H, "heroic_strike")
    end)

    it("keeps boss priority on a normal outdoor add while its party fights the world boss", function()
        local H = fixture.warrior(40, 45, {
            talents = shieldSlam,
            group = 5,
            instance = "none",
            classification = "normal",
            threat = 3,
            revenge = true,
            shieldBlock = true,
        })
        expectNow(H, "revenge")
        local ctl = H.ctl
        ctl.exists.nameplate1, ctl.level.nameplate1, ctl.distance.nameplate1 = true, -1, 25
        ctl.guid.nameplate1 = "Creature-0-0-0-0-347-000003"
        ctl.unitCombat.nameplate1 = true
        ctl.inParty.nameplate1target = true
        H.Fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
        expectNow(H, "shield_slam")
        ctl.exists.nameplate1 = false
        H.Fire("NAME_PLATE_UNIT_REMOVED", "nameplate1")
        expectNow(H, "revenge")
    end)
end)
