local headless = require("Game.harness.headless")
local SECRET = require("Game.State.helpers.fake_api").SECRET

local function boot(spec, style, instance, level, rank)
    local H = headless.new({
        pack = spec .. " (wowsims.com)",
        character = {
            class = "ROGUE",
            classID = 4,
            specID = 1488,
            level = level,
            known = rank and { 1752, rank } or { 1752 },
            power = { type = 3, token = "ENERGY", max = 100, value = 100 },
            instanceType = instance,
        },
        beforeLoad = function(h)
            h.ctl.combat, h.ctl.exists.target = false, false
            h.ctl.distance.target = 40
            if rank then
                h.ctl.usable[rank] = { true, false }
            end
            h.env.IsMounted = function()
                return h.ctl.mounted == true
            end
        end,
    })
    assert.are.same({}, H.loadErrors)
    local conf = H.Hekili.DB.profile.displays.Primary
    conf.style, conf.visibility.advanced = style, true
    local vis = (instance == "arena" or instance == "pvp") and conf.visibility.pvp or conf.visibility.pve
    vis.always, vis.target, vis.combat, vis.combatTarget = 0, 0, 0, 0.75
    H.Hekili:BuildUI()
    H.Hekili:UpdateDisplayVisibility()
    return H, H.env.HekiliDisplayPrimary, conf
end

local function draw(H, d)
    d.__scripts.OnUpdate(d, 0.55)
    assert(headless.cycle(H, H.ctl.now + 0.55))
    d.__scripts.OnUpdate(d, 0.55)
    assert.are.same({}, H.errors)
end

describe("Rogue Stealth on a hidden Primary", function()
    for _, case in ipairs({
        { "Combat", "classic", "none", 1, 1784 },
        { "Assassination", "timeline", "party", 24, 1785 },
        { "Subtlety", "classic", "arena", 60, 1787 },
    }) do
        it("shows only the learned rank at range and clears it on " .. case[1] .. " " .. case[3], function()
            local H, d = boot(unpack(case))
            draw(H, d)
            assert.are.equal(0, d.alpha)
            H.ctl.exists.target = true
            H.Fire("PLAYER_TARGET_CHANGED")
            draw(H, d)
            assert.are.equal(0.75, d.alpha)
            assert.are.equal("stealth", assert(d.upkeepCue).action)
            assert.are.equal("stealth", H.Hekili.Engine.Output.Primary.recs[1].actionName)
            assert.are.equal(case[5], d.upkeepOnly.ranks[H.Hekili.Client.KnownRank(d.upkeepOnly.ranks)])
            assert.is_not_nil(d.upkeepCue.button)
            assert.are.equal(0, d.Buttons[1].recIndex)

            H.ctl.stealthed = true
            H.Fire("UPDATE_STEALTH")
            draw(H, d)
            assert.are.equal(0, d.alpha)
            assert.is_nil(d.upkeepCue.button)
        end)
    end

    it("cues an attackable mob fighting someone else and retires the cue on player or unknown targets", function()
        for _, instance in ipairs({ "none", "pvp", "arena" }) do
            local H, d, conf = boot("Combat", "classic", instance, 20, 1785)
            H.ctl.exists.target, H.ctl.unitCombat.target = true, true
            H.ctl.exists.targettarget, H.ctl.unitIs.targettarget = true, "party1"
            H.Fire("PLAYER_TARGET_CHANGED")
            draw(H, d)
            assert.are.equal("stealth", assert(d.upkeepCue).action, instance)
            for _, player in ipairs({ true, SECRET }) do
                H.ctl.isPlayer.target = player
                H.Fire("PLAYER_TARGET_CHANGED")
                draw(H, d)
                assert.are.equal(0, d.alpha, instance)
                assert.is_nil(d.upkeepCue.button)
            end

            -- A normally visible queue must also skip Stealth against a hostile player.
            conf.visibility.advanced = false
            conf.visibility.pvp.alpha, conf.visibility.pve.alpha = 1, 1
            H.ctl.isPlayer.target = true
            H.Fire("PLAYER_TARGET_CHANGED")
            draw(H, d)
            local out = H.Hekili.Engine.Output.Primary
            assert.are.equal(1, d.alpha)
            for i = 1, out.count do
                assert.is_not_equal("stealth", out.recs[i].actionName, instance)
            end
        end
    end)

    it("honors spell and display eligibility through target changes", function()
        local H, d, conf = boot("Combat", "classic", "raid", 36, 1785)
        H.ctl.exists.target = true
        H.Fire("PLAYER_TARGET_CHANGED")
        draw(H, d)
        local cue = assert(d.upkeepCue)
        local function hidden()
            draw(H, d)
            assert.are.equal(0, d.alpha)
            assert.is_nil(cue.button)
        end
        H.ctl.friendly.target = true
        H.Fire("PLAYER_TARGET_CHANGED")
        hidden()
        H.ctl.friendly.target, H.ctl.dead.target = false, true
        hidden()
        H.ctl.dead.target, H.ctl.mounted = false, true
        hidden()
        H.ctl.mounted, H.ctl.usable[1785] = false, { false, false }
        hidden()
        H.ctl.usable[1785] = { true, false }
        H.ctl.cooldown[1785] = { isActive = true, isOnGCD = false, startTime = H.ctl.now, duration = 10 }
        H.Fire("SPELL_UPDATE_COOLDOWN")
        hidden()
        H.ctl.cooldown[1785] = nil
        H.Fire("SPELL_UPDATE_COOLDOWN")
        draw(H, d)
        assert.is_not_nil(cue.button)
        conf.enabled = false
        H.Hekili:UpdateDisplayVisibility()
        assert.is_false(d.Active)
        assert.is_nil(cue.button)
    end)

    it("uses the regular queue when visible and stops the hidden cue in combat", function()
        local H, d, conf = boot("Combat", "timeline", "pvp", 60, 1787)
        conf.visibility.pvp.target = 0.5
        H.ctl.exists.target = true
        H.Fire("PLAYER_TARGET_CHANGED")
        draw(H, d)
        assert.are.equal(0.5, d.alpha)
        assert.is_nil(d.upkeepOnly)
        assert.are.equal("stealth", H.Hekili.Engine.Output.Primary.recs[1].actionName)

        conf.visibility.advanced, conf.visibility.pvp.alpha = false, 0
        draw(H, d)
        assert.are.equal("stealth", assert(d.upkeepCue).action)
        H.ctl.combat = true
        H.Fire("PLAYER_REGEN_DISABLED")
        draw(H, d)
        assert.are.equal(0, d.alpha)
        assert.is_nil(d.upkeepCue.button)
    end)

    it("honors Start in Stealth on the hidden display for a planned raid pull", function()
        local H, d = boot("Combat", "classic", "raid", 60, 1787)
        H.ctl.exists.target = true
        H.ctl.classification = "worldboss"
        H.Fire("PLAYER_TARGET_CHANGED")
        draw(H, d)
        assert.are.equal(0, d.alpha)
        assert.is_nil(d.upkeepCue)

        assert.is_true(H.ns.SetSpecSetting(H.Hekili.State.spec.id, "start_in_stealth", true))
        draw(H, d)
        assert.are.equal("stealth", assert(d.upkeepCue).action)
    end)

    it("respects a disabled Stealth action in the active spec", function()
        local H, d = boot("Combat", "classic", "none", 20, 1785)
        local current = H.Hekili.Engine.settings.specs[H.Hekili.State.spec.id]
        current.abilities.stealth.disabled = true
        H.Hekili:SettingsChanged()
        H.ctl.exists.target = true
        H.Fire("PLAYER_TARGET_CHANGED")
        draw(H, d)
        assert.is_nil(d.upkeepCue)
    end)

    it("keeps an untrained Rogue's display hidden", function()
        local H, d = boot("Combat", "timeline", "scenario", 1)
        H.ctl.exists.target = true
        H.Fire("PLAYER_TARGET_CHANGED")
        draw(H, d)
        assert.are.equal(0, d.alpha)
    end)
end)
