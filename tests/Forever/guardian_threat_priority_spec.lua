local feral = require("Forever.helpers.feral_pve")
local headless = require("Game.harness.headless")
local SECRET = require("Game.State.helpers.fake_api").SECRET

local function pull(options)
    local o = {
        spec = "Guardian",
        level = 44,
        form = "bear_form",
        instance = "party",
        role = "TANK",
        group = 5,
        swaps = true,
        combat = true,
        rage = 51,
        known = { 5487, 6807, 779, 6795, 407995 }, -- Bear, Maul, Swipe, Growl, Primal Bite
        plate = true,
    }
    for k, v in pairs(options or {}) do
        o[k] = v
    end
    local setup = o.setup
    o.setup = function(H, c)
        -- Both nameplates remain visible when the player tabs from the original target to the add.
        c.threat.nameplate1, c.level.nameplate1, c.exists.nameplate1target = 2, 44, true
        c.exists.nameplate2, c.guid.nameplate2, c.unitIs.nameplate2 = true, c.guid.target, "target"
        c.distance.nameplate2, c.level.nameplate2 = 3, 44
        c.threat.nameplate2, c.unitCombat.nameplate2 = c.threat.target, true
        c.exists.nameplate2target, c.unitIs.nameplate2target = true, c.unitIs.targettarget
        H.Fire("NAME_PLATE_UNIT_ADDED", "nameplate2")
        H.ns.getNumberTargets = function()
            return 2, 2
        end
        if setup then
            setup(H, c)
        end
    end
    return feral.druid(o)
end

local function landOnAdd(H)
    local c = H.ctl
    c.guid.target, c.unitIs.target = c.guid.nameplate1, "nameplate1"
    c.unitIs.nameplate2, c.unitIs.nameplate1 = nil, "target"
    c.threat.target, c.unitIs.targettarget = c.threat.nameplate1, c.unitIs.nameplate1target
    H.Fire("PLAYER_TARGET_CHANGED")
    assert(headless.cycle(H, c.now + 0.25))
    assert.are.same({}, H.errors)
    return H.Hekili.Engine.Output.Primary.recs[1]
end

local function switchThenAttack(o, attack)
    local first, out, H = pull(o)
    assert.are.equal("recover_threat", first)
    assert.are.equal("cycle", out.recs[1].indicator)
    local engine = H.Hekili.Engine
    engine.TargetSwapShown("Primary", out.recs[1])
    assert.is_true(engine.Output.status.swapPending)
    local rec = landOnAdd(H)
    assert.are.equal(attack, rec.actionName)
    assert.are_not.equal("cycle", rec.indicator)
    assert.are.equal(0, rec.time)
end

local function biteCooling(H, c)
    c.cooldown[407995] = { isActive = true, isOnGCD = false, startTime = c.now, duration = 15 }
    H.Fire("SPELL_UPDATE_COOLDOWN")
end

describe("Bear target swaps for an insecure threat lead", function()
    for _, spec in ipairs({ "Guardian", "Feral" }) do
        it("directs a ready Primal Bite to the weaker threat target in " .. spec, function()
            switchThenAttack({ spec = spec, rage = 30 }, "primal_bite")
        end)
    end

    it("directs surplus Maul to the add while Primal Bite cools or is unlearned, even with Swipe trained", function()
        switchThenAttack({ setup = biteCooling }, "maul")
        switchThenAttack({ known = { 5487, 6807, 779, 6795 } }, "maul")
        assert.are_not.equal("recover_threat", (pull({ rage = 50, setup = biteCooling })))
        assert.are_not.equal("recover_threat", (pull({ known = { 5487, 779, 6795 } })))
    end)

    it("keeps its target if the only available single-target attack is already queued", function()
        local first = pull({
            setup = function(H, c)
                biteCooling(H, c)
                c.current[6807] = true
            end,
        })
        assert.are.equal("swipe_bear", first)
    end)

    it("stays on a threatened current target and gives a loose healer pickup priority", function()
        assert.are.equal("primal_bite", (pull({ threat = 2 }))) -- both mobs have an insecure lead
        assert.are.equal("growl", (pull({ threat = 0, victim = "party1", victimRole = "HEALER" })))
    end)

    it("requires a reachable, uncontrolled add confirmed to need threat and the player's swap setting", function()
        for _, o in ipairs({
            { swaps = false },
            { plateDistance = 12 },
            { boss = true },
            { enemyHealth = 100 },
            {
                setup = function(_, c)
                    c.unitHealth.nameplate1, c.unitHealthMax.nameplate1 = 100, 1000
                end,
            },
            {
                setup = function(_, c)
                    c.threat.nameplate1 = 3
                end,
            },
            {
                setup = function(_, c)
                    c.threat.nameplate1 = SECRET
                end,
            },
            {
                setup = function(_, c)
                    c.unitCombat.nameplate1 = false
                end,
            },
            {
                setup = function(H)
                    H.Hekili:FireToggle("mode", "single")
                end,
            },
            {
                setup = function(_, c)
                    c.exists.party1, c.isPlayer.party1, c.groupRoles.party1 = true, true, "TANK"
                    c.unitIs.nameplate1target, c.threat.nameplate1 = "party1", 0
                end,
            },
            {
                setup = function(H, c)
                    c.auras.nameplate1 = { HELPFUL = {}, HARMFUL = { { spellId = 118, sourceUnit = "party1" } } }
                    H.Fire("UNIT_AURA", "nameplate1")
                end,
            },
        }) do
            assert.are_not.equal("recover_threat", (pull(o)))
        end
    end)
end)
