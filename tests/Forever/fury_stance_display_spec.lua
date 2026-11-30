local headless = require("Game.harness.headless")
local world = require("Forever.helpers.warrior_world")

local function boot(style)
    local character = world.Fury.character()
    character.level, character.form, character.power.value = 38, 3, 0
    character.talents, character.known = {}, { 2457, 71, 2458, 1310185 }
    local H = headless.new({
        character = character,
        pack = "Fury (wowsims.com)",
        beforeLoad = function(h)
            h.ctl.combat, h.ctl.exists.target = false, false
            h.ctl.cvars.nameplateShowAll, h.ctl.cvars.nameplateShowEnemies = "1", "1"
            h.ctl.usable[2457] = { true, false }
            h.env.IsMounted = function()
                return h.ctl.mounted == true
            end
        end,
    })
    assert.are.same({}, H.loadErrors)
    local conf = H.Hekili.DB.profile.displays.Primary
    conf.style, conf.visibility.advanced = style, true
    local vis = conf.visibility.pve
    vis.always, vis.combat, vis.target, vis.combatTarget, vis.hideMounted = 0, 0, 1, 1, true
    H.Hekili:BuildUI()
    H.Hekili:UpdateDisplayVisibility()
    return H, H.env.HekiliDisplayPrimary, vis
end

-- The display itself subscribes to Primary only while its normal queue or its stance cue is visible.
local function draw(H, display)
    display.__scripts.OnUpdate(display, 0.55)
    assert(headless.cycle(H, H.ctl.now + 0.55))
    display.__scripts.OnUpdate(display, 0.55)
    assert.are.same({}, H.errors)
end

describe("Fury's between-pull stance on a hidden Primary", function()
    for _, style in ipairs({ "classic", "timeline" }) do
        it("shows only the ready stance with no target and clears it on the " .. style .. " display", function()
            local H, d = boot(style)
            draw(H, d)
            assert.are.equal("battle_stance", H.Hekili.Engine.Output.Primary.recs[1].actionName)
            assert.are.equal("battle_stance", assert(d.upkeepCue).action)
            assert.is_not_nil(d.upkeepCue.button)
            assert.are.equal(0, d.Buttons[1].recIndex)

            H.ctl.form = 1
            H.Fire("UPDATE_SHAPESHIFT_FORM")
            draw(H, d)
            assert.are.equal(0, d.alpha)
            assert.is_nil(d.upkeepCue.button)
        end)
    end

    it("respects mounting, combat, raids and a completely hidden display", function()
        local H, d, vis = boot("classic")
        local function hidden()
            draw(H, d)
            assert.are.equal(0, d.alpha)
            assert.is_nil(d.upkeepOnly)
        end
        H.ctl.mounted = true
        H.Fire("PLAYER_MOUNT_DISPLAY_CHANGED")
        hidden()
        H.ctl.mounted, H.ctl.combat = false, true
        H.Fire("PLAYER_REGEN_DISABLED")
        hidden()
        H.ctl.instanceType, H.ctl.combat = "raid", false
        H.Fire("PLAYER_REGEN_ENABLED")
        hidden()
        H.ctl.instanceType = "none"
        vis.target, vis.combatTarget = 0, 0
        hidden()
    end)
end)
