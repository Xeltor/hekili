local fixture = require("Forever.helpers.protection_leveling")
local SECRET = require("Game.State.helpers.fake_api").SECRET
local headless = require("Game.harness.headless")
local gate = require("Forever.helpers.protection_gate")

local emergency = { last_stand = true, shield_wall = true, healthstone = true, healing_potion = true }

local function stockTank(health)
    local H = fixture.warrior(60, 90, {
        classification = "normal",
        health = health,
        potion = true,
        revenge = true,
        talents = { [12975] = 1, [23922] = 1 },
    })
    H.ctl.itemCount[5512] = 1
    H.ctl.items[5512] = { "Minor Healthstone", icon = 538745 }
    H.Fire("BAG_UPDATE_DELAYED")
    return H
end

local function checkQueue(H)
    local out = H.Hekili.Engine.Output.Primary
    assert.is_true(out.count >= 3)
    for i = 1, 3 do
        assert.is_nil(emergency[out.recs[i].actionName], out.recs[i].actionName)
    end
end

describe("Protection player-health cues and the normal recommendation queue", function()
    it("leaves emergency actions out of Primary when only a held low health band is known", function()
        local H = stockTank(SECRET)
        local VS, facade = H.ns.VirtualState, H.ns.Facade
        local previousHealth, previousKnown = VS.Health, facade.Known
        -- The health source may hold its last band for up to one second while a healed player's
        -- raw health is secret. Model that published source record independently of the native UI.
        local held = { lo = 0.1, hi = 0.11, est = 0.105, conf = 0.99, basis = "observed" }
        VS.Health = function(unit, now)
            if unit == "player" then
                return held
            end
            return previousHealth(unit, now)
        end
        facade.Known = function(kind, ...)
            if kind == facade.KNOWN_HEALTH then
                return true
            end
            return previousKnown(kind, ...)
        end
        assert.is_nil(facade.PlayerHealthFraction())
        fixture.read(H, 0.2)
        assert.is_true(H.Hekili.State.health.known)
        checkQueue(H)
        assert.are.equal("last_stand", H.Hekili.Engine.Output.Primary.healthCues[1].action)

        H.ctl.combat = false
        H.Fire("PLAYER_REGEN_ENABLED")
        fixture.read(H, 0.2)
        local out = H.Hekili.Engine.Output.Primary
        for i = 1, out.count do
            assert.is_nil(emergency[out.recs[i].actionName], out.recs[i].actionName)
        end
    end)

    for _, case in ipairs({
        { level = 12, action = "healing_potion", percent = 25, options = { potion = true } },
        { level = 30, action = "last_stand", percent = 40, options = { talents = { [12975] = 1 } } },
    }) do
        it("keeps " .. case.action .. " in its health layer until current health qualifies", function()
            case.options.health = SECRET
            local H = fixture.warrior(case.level, 25, case.options)
            local facade, belief = H.ns.Facade, H.ns.VirtualState
            local known, healthMax = facade.Known, belief.HealthMax
            -- A newly available client maximum can precede a usable health observation after reload.
            -- Keep the test on the protected fallback line, independent of when the harness polls.
            facade.Known = function(kind, ...)
                if kind == facade.KNOWN_HEALTH then
                    return false
                end
                return known(kind, ...)
            end
            belief.HealthMax = function(unit)
                if unit == "player" then
                    return 100
                end
                return healthMax(unit)
            end
            H.ctl.unitHealthMax.player = 2000

            local threshold = 2000 * case.percent / 100
            for _, current in ipairs({ SECRET, 2000, threshold + 1, threshold }) do
                H.ctl.unitHealth.player = current
                H.Fire("UNIT_HEALTH", "player")
                local first = fixture.read(H)
                local out = H.Hekili.Engine.Output.Primary
                if rawequal(current, SECRET) then
                    assert.are.equal(case.action, out.healthCues[1].action)
                    assert.are.equal(case.percent, out.healthCues[1].percent)
                end
                if rawequal(current, threshold) then
                    assert.are.equal(case.action, first, "at the configured cutoff")
                else
                    assert.are_not.equal(case.action, first, "health hidden or above the cutoff")
                end
            end
        end)
    end

    it("keeps all three Primary slots free of emergency abilities at full health", function()
        local H = stockTank(1000)
        fixture.read(H)
        checkQueue(H)
    end)

    it("respects the eligible Warrior racial's configured threshold during combat", function()
        for _, racial in ipairs({
            { race = "Dwarf", action = "stoneform", id = 20594, dispel = "Poison" },
            { race = "Orc", action = "shatter_curse", id = 1299026, dispel = "Curse" },
        }) do
            local character = gate.content(60).character()
            character.race = racial.race
            character.known[#character.known + 1] = racial.id
            local H = headless.new({ character = character, pack = fixture.PACK })
            local ctl, profile = H.ctl, H.Hekili.DB.profile
            profile.toggles.defensives.separate = false
            assert.is_true(H.ns.SetSpecSetting(H.Hekili.State.spec.id, racial.action .. "_health", 73))
            ctl.unitHealth.player, ctl.unitHealthMax.player, ctl.healthPlain = SECRET, 1000, true
            ctl.distance.target, ctl.unitCombat.target = 3, true
            ctl.exists.targettarget, ctl.unitIs.targettarget = true, "player"
            ctl.auras.player.HARMFUL[1] = {
                name = "Removable effect",
                spellId = 900001,
                dispelName = racial.dispel,
                duration = 10,
                expirationTime = ctl.now + 10,
                applications = 1,
            }
            H.Fire("UNIT_AURA", "player")
            H.Fire("PLAYER_TARGET_CHANGED")
            ctl.combat = true
            H.Fire("PLAYER_REGEN_DISABLED")
            H.Hekili.Engine.Subscribe("Primary", function() end)
            assert.are_not.equal(racial.action, fixture.read(H))
            local cues = H.Hekili.Engine.Output.Primary.healthCues
            local threshold
            for i = 1, cues.n do
                if cues[i].action == racial.action then
                    threshold = cues[i].percent
                end
            end
            assert.are.equal(73, threshold, racial.action)
        end
    end)
end)
