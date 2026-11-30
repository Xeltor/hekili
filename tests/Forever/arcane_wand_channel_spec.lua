local f = require("Forever.helpers.arcane_leveling")

local function wandMage()
    return f.mage(25, { 116, 5019, 5143 }, {
        weapon = { 11288, "Greater Magic Wand", "INVTYPE_RANGEDRIGHT", 2, 19 },
        range = 15,
        beforeLoad = function(h)
            h.ctl.ranged = { 1.8, 22, 41, 0, 0, 1 }
            h.env.UnitCastingInfo = function(unit)
                local c = h.ctl.casting
                if unit == "player" and c then
                    return "Cast", "", 0, c[1], c[2], false, 1, false, c.spell
                end
            end
        end,
    })
end

local function startChannel(H, spell, seconds)
    local start = H.ctl.now
    H.ctl.channel = { start * 1000, (start + seconds) * 1000, spell = spell }
    H.Fire("UNIT_SPELLCAST_CHANNEL_START", "player", "Cast-" .. spell, spell)
    H.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-" .. spell, spell)
end

describe("Arcane leveling while a wand is firing", function()
    for _, style in ipairs({ "classic", "timeline" }) do
        it(
            "draws Frostbolt's " .. style .. " cooldown swipe only until the real global cooldown during Shoot",
            function()
                local H = wandMage()
                H.Hekili.DB.profile.displays.Primary.style = style
                H.Hekili:BuildUI()
                local display = H.env.HekiliDisplayPrimary
                local buttons = style == "classic" and display.Buttons or display.styleFrames.timeline.cells
                for i = 1, 2 do
                    buttons[i].Cooldown.SetCooldown = function(cd, start, duration)
                        rawset(cd, "observedStart", start)
                        rawset(cd, "observedDuration", duration)
                    end
                end
                local function draw(dt)
                    local key, rec = f.pick(H, dt)
                    assert.are.equal("frostbolt", key)
                    display.__scripts.OnUpdate(display, dt)
                    local i = style == "classic" and 1 or display.styleFrames.timeline.press
                    local button = buttons[i]
                    assert.are.equal(rec, button.Recommendation)
                    assert.are.equal(rec.exact_time, button.ExactTime)
                    return button.Cooldown, rec.exact_time
                end
                H.Fire("START_AUTOREPEAT_SPELL")
                startChannel(H, 5019, 1.8)
                local t = H.ctl.now
                local gcd = H.Hekili.Engine.Registry.GCD_SPELL
                H.ctl.cooldown[gcd] = { isActive = true, isOnGCD = true, startTime = t, duration = 1 }
                H.Fire("SPELL_UPDATE_COOLDOWN")
                local cd, exact = draw(0.2)
                assert.is_near(t + 1, exact, 0.01)
                assert.is_near(exact, cd.observedStart + cd.observedDuration, 0.01)
                H.ctl.cooldown[gcd] = nil
                H.Fire("SPELL_UPDATE_COOLDOWN")
                cd, exact = draw(0.85) -- the wand's bar still has 0.75 seconds left
                assert.is_near(H.ctl.now, exact, 0.01)
                assert.are.equal(0, cd.observedDuration)
            end
        )
    end

    it("offers a due Frostbolt throughout repeating Shoot bars when the global cooldown is ready", function()
        local H = wandMage()
        H.Fire("START_AUTOREPEAT_SPELL")
        for _ = 1, 2 do
            startChannel(H, 5019, 1.8)
            local key, rec = f.pick(H, 0.1)
            assert.are.equal("frostbolt", key)
            assert.is_near(0, rec.time, 0.01)
            H.ctl.now = H.ctl.now + 1.71
        end
    end)

    it("shows an observed free Missiles at the real global cooldown during a wand shot", function()
        local H = wandMage()
        H.Fire("START_AUTOREPEAT_SPELL")
        startChannel(H, 5019, 1.8)
        local t = H.ctl.now
        local gcd = H.Hekili.Engine.Registry.GCD_SPELL
        H.ctl.cooldown[gcd] = { isActive = true, isOnGCD = true, startTime = t, duration = 1 }
        H.Fire("SPELL_UPDATE_COOLDOWN")
        H.ctl.auras.player.HELPFUL[1] = { spellId = 400589, duration = 15, expirationTime = t + 15, applications = 1 }
        H.Fire("UNIT_AURA", "player")
        local key, rec = f.pick(H, 0.2)
        assert.are.equal("arcane_missiles", key)
        assert.is_near(0.8, rec.time, 0.02)
    end)

    it("keeps the next spell ready when the player's wand windup is reported as a cast", function()
        local H = wandMage()
        H.Fire("START_AUTOREPEAT_SPELL")
        local t = H.ctl.now
        H.ctl.casting = { t * 1000, (t + 1.8) * 1000, spell = 5019 }
        H.Fire("UNIT_SPELLCAST_START", "player", "Cast-shot", 5019)
        local key, rec = f.pick(H, 0.1)
        assert.are.equal("frostbolt", key)
        assert.is_near(0, rec.time, 0.01)
        H.ctl.casting = nil
        local success = H.ctl.now
        H.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-shot", 5019)
        f.pick(H, 0.1)
        assert.is_near(success, H.Hekili.Class.abilities.shoot.realCast, 0.11)
    end)

    it("preserves an actual Arcane Missiles channel when auto-repeat stops", function()
        local H = wandMage()
        H.Fire("START_AUTOREPEAT_SPELL")
        startChannel(H, 5143, 3)
        H.Fire("STOP_AUTOREPEAT_SPELL")
        local key, rec = f.pick(H, 0.2)
        assert.are.equal("frostbolt", key)
        assert.is_near(2.8, rec.time, 0.02)
    end)

    it("lets a visible finishing shot land when auto-repeat status has not arrived", function()
        local H = wandMage()
        H.ctl.unitHealth.target = 10
        H.Fire("UNIT_HEALTH", "target")
        assert.are.equal("shoot", f.pick(H))
        startChannel(H, 5019, 1.8)
        assert.is_nil(f.pick(H, 0.1))
        H.ctl.channel = nil
        H.Fire("UNIT_SPELLCAST_CHANNEL_STOP", "player", "Cast-5019", 5019)
        assert.are.equal("shoot", f.pick(H))
    end)
end)
