local headless = require("Game.harness.headless")

describe("Wand Shoot recommendations", function()
    local casters = {
        { class = "MAGE", classID = 8, specID = 1485, pack = "Arcane (wowsims.com)", known = { 116, 5019 } },
        { class = "PRIEST", classID = 5, specID = 1487, pack = "Shadow (wowsims.com)", known = { 5019 } },
        { class = "WARLOCK", classID = 9, specID = 1490, pack = "Affliction (wowsims.com)", known = { 5019 } },
    }

    for _, caster in ipairs(casters) do
        it("uses the canonical wand icon on " .. caster.class, function()
            local H = headless.new({
                pack = caster.pack,
                character = {
                    class = caster.class,
                    classID = caster.classID,
                    specID = caster.specID,
                    level = 10,
                    known = caster.known,
                    power = { type = 0, token = "MANA", max = 1000, value = 0 },
                    items = { [18] = { 11287, "Lesser Magic Wand", "INVTYPE_RANGEDRIGHT", 2, 19 } },
                    ranges = { [5019] = { 0, 30 } },
                },
                beforeLoad = function(h)
                    h.ctl.usable[5019] = { true, false }
                    h.ctl.regen[0] = { 0, 0 }
                end,
            })
            assert.are.same({}, H.loadErrors)
            if caster.class == "PRIEST" then
                -- Shadow's built-in priority has no wand line. Exercise a player's custom Shoot priority.
                local hk = H.Hekili
                local spec = hk.State.spec.id
                assert.are.equal("shadow", hk.State.spec.key)
                hk.DB.profile.packs["Test Wand"] = {
                    spec = spec,
                    builtIn = false,
                    lists = { default = { { enabled = true, action = "shoot", use_off_gcd = 1 } } },
                }
                hk:SwitchPriority(hk.DB.profile.specs[spec], "Test Wand", true)
                hk:LoadScripts()
                hk:ReviewPacks()
            end
            local ctl = H.ctl
            ctl.distance.target, ctl.level.target, ctl.classification = 15, 10, "normal"
            ctl.unitCombat.target, ctl.exists.targettarget = true, true
            ctl.unitIs.targettarget, ctl.threat.target = "player", 3
            H.Fire("PLAYER_TARGET_CHANGED")
            assert(headless.cycle(H, ctl.now + 0.2))
            ctl.combat = true
            H.Fire("PLAYER_REGEN_DISABLED")

            local engine = H.Hekili.Engine
            assert.is_true(engine.Subscribe("Primary", function() end))
            assert(headless.cycle(H, ctl.now + 0.2))
            assert.are.same({}, H.errors)
            local primary = engine.Output.Primary
            assert.are.equal("shoot", primary.recs[1].actionName)
            assert.are.equal(132317, primary.recs[1].texture)

            engine.settings.specs[H.Hekili.State.spec.id].abilities.shoot.icon = 132223
            assert(headless.cycle(H, ctl.now + 0.2))
            assert.are.equal("shoot", primary.recs[1].actionName)
            assert.are.equal(132223, primary.recs[1].texture)
        end)
    end
end)
