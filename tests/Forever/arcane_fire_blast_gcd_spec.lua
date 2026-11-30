local f = require("Forever.helpers.arcane_leveling")
local SECRET = require("Game.State.helpers.fake_api").SECRET

local function combat(wand, lifetime, hp, shotSpeed)
    local H = f.mage(20, { 116, 2136, 5019, 5143 }, {
        range = 15,
        targetHealth = hp or SECRET,
        weapon = wand and { 11288, "Greater Magic Wand", "INVTYPE_RANGEDRIGHT", 2, 19 } or nil,
        beforeLoad = function(h)
            h.ctl.ranged = { shotSpeed or 3, 12, 18, 0, 0, 1 }
        end,
    })
    H.Hekili.GetTTD = function()
        return lifetime
    end
    if wand == true then
        H.Fire("START_AUTOREPEAT_SPELL")
    end
    local gcd = H.Hekili.Engine.Registry.GCD_SPELL
    local start = H.ctl.now
    H.ctl.cooldown[gcd] = { isActive = true, isOnGCD = true, startTime = start, duration = 1.5 }
    H.Fire("SPELL_UPDATE_COOLDOWN")

    local function at(elapsed)
        if elapsed >= 1.5 and H.ctl.cooldown[gcd] then
            H.ctl.cooldown[gcd] = nil
            H.Fire("SPELL_UPDATE_COOLDOWN")
        end
        return f.pick(H, start + elapsed - H.ctl.now)
    end
    return H, at
end

local function throughout(at, expected)
    local observations, wanted = {}, {}
    for _, elapsed in ipairs({ 0.1, 0.5, 1.3, 1.5, 1.6 }) do
        observations[elapsed] = at(elapsed) or false
        wanted[elapsed] = expected or false
    end
    assert.are.same(wanted, observations, "published Primary actions by elapsed seconds")
end

describe("Arcane Fire Blast across the global cooldown", function()
    for _, wanding in ipairs({ false, true }) do
        local context = wanding and "while a slow wand repeats" or "without a wand"
        for _, lifetime in ipairs({ 3.5, 4 }) do
            it(("keeps Frostbolt at an unchanged %.1fs estimate %s"):format(lifetime, context), function()
                local _, at = combat(wanding, lifetime)
                throughout(at, "frostbolt")
            end)
        end

        it("keeps an observed three-second Fire Blast through readiness " .. context, function()
            local _, at = combat(wanding, 3)
            throughout(at, "fire_blast")
        end)

        it("keeps a lethal Fire Blast through readiness with unknown time to die " .. context, function()
            -- Twenty-four health is within Rank 1 Fire Blast's minimum. Two slow shots would arrive too late.
            local _, at = combat(wanding, 3600, 24)
            throughout(at, "fire_blast")
        end)
    end

    it("leaves an active fast wand firing when its next shot is lethal", function()
        local _, at = combat(true, 3600, 12, 1.2)
        throughout(at, nil)
    end)

    it("resumes Frostbolt with an active fast wand when a stable estimate stays above three seconds", function()
        local _, at = combat(true, 3.5, SECRET, 1.2)
        throughout(at, "frostbolt")
    end)

    for _, wand in ipairs({ "idle", true }) do
        local context = wand == true and "repeating" or "idle"
        for _, anchored in ipairs({ false, true }) do
            local history = anchored and "after a ranged swing" or "before any ranged swing"
            it(("keeps a timely 1.3s %s wand at a 2.5s estimate %s"):format(context, history), function()
                local H, at = combat(wand, 2.5, SECRET, 1.3)
                local start = H.ctl.now
                if anchored then
                    H.Fire("PLAYER_SWING", 1.3, 2)
                end
                local expected
                if wand == "idle" then
                    expected = "shoot"
                end
                throughout(at, expected)
                assert.are.equal(anchored and start or 0, H.ns.VirtualState.LastSwing(3))
            end)
        end
    end

    for _, proc in ipairs({ { "Clearcasting", 12536, 3 }, { "Missile Barrage", 400589, 2.5 } }) do
        it("keeps two free missiles ahead of Fire Blast throughout " .. proc[1], function()
            local H, at = combat(true, proc[3], SECRET, 1.3)
            H.ctl.auras.player.HELPFUL[1] =
                { spellId = proc[2], expirationTime = H.ctl.now + 15, duration = 15, applications = 1 }
            H.Fire("UNIT_AURA", "player")
            throughout(at, "arcane_missiles")
        end)
    end

    it("shows Fire Blast when a new estimate reaches the finisher window", function()
        local H, at = combat(false, 6)
        assert.are.equal("frostbolt", (at(0.1)))
        H.Hekili.GetTTD = function()
            return 3
        end
        assert.are.equal("fire_blast", (at(1.3)))
        assert.are.equal("fire_blast", (at(1.5)))
    end)

    it("changes the spell when the target moves beyond Fire Blast range at readiness", function()
        local H, at = combat(false, 3)
        assert.are.equal("fire_blast", (at(0.1)))
        assert.are.equal("fire_blast", (at(1.3)))
        H.ctl.distance.target = 25
        assert.are.equal("frostbolt", (at(1.5)))
    end)

    it("changes the spell when Fire Blast acquires a real cooldown", function()
        local H, at = combat(false, 3)
        assert.are.equal("fire_blast", (at(0.1)))
        assert.are.equal("fire_blast", (at(1.3)))
        H.ctl.cooldown[2136] = { isActive = true, isOnGCD = false, startTime = H.ctl.now, duration = 8 }
        H.Fire("SPELL_UPDATE_COOLDOWN", 2136)
        assert.are.equal("frostbolt", (at(1.5)))
    end)

    it("spends a newly observed free Missiles proc if two missiles can still land", function()
        local H, at = combat(false, 3)
        assert.are.equal("fire_blast", (at(0.1)))
        assert.are.equal("fire_blast", (at(1.3)))
        H.ctl.auras.player.HELPFUL[1] =
            { spellId = 400589, expirationTime = H.ctl.now + 15, duration = 15, applications = 1 }
        H.Fire("UNIT_AURA", "player")
        assert.are.equal("arcane_missiles", (at(1.5)))
    end)
end)
