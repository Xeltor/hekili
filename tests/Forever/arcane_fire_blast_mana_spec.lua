local f = require("Forever.helpers.arcane_leveling")

local function mage(mana, options)
    options = options or {}
    options.range, options.mana = 10, mana
    options.beforeLoad = function(h)
        local regen = options.regen or 7
        local free = options.buffs and options.buffs[12536] ~= nil
        local affordable = mana >= 40 or free == true
        h.ctl.regen[0] = { regen, regen }
        h.ctl.usable[2136] = { affordable, not affordable }
        h.ctl.usable[205] = { mana >= 35 or free == true, mana < 35 and not free }
    end
    return f.mage(8, { 133, 143, 116, 205, 2136 }, options)
end

local function gainMana(h, amount)
    h.ctl.power[0] = amount
    h.ctl.usable[2136] = { true, false }
    h.Fire("UNIT_POWER_FREQUENT", "player", "MANA")
    h.Fire("SPELL_UPDATE_USABLE")
end

local function startGCD(h)
    local t = h.ctl.now
    local gcd = h.Hekili.Engine.Registry.GCD_SPELL
    h.ctl.cooldown[gcd] = { isActive = true, isOnGCD = true, startTime = t, duration = 1.5 }
    h.Fire("SPELL_UPDATE_COOLDOWN")
    return function(elapsed)
        if elapsed >= 1.5 then
            h.ctl.cooldown[gcd] = nil
            h.Fire("SPELL_UPDATE_COOLDOWN")
        end
        return (f.pick(h, t + elapsed - h.ctl.now))
    end
end

describe("Arcane leveling Fire Blast mana during the global cooldown", function()
    it("keeps the affordable Frostbolt while the forecast expects mana that has not arrived", function()
        local h = mage(37, { targetHealth = 15 })
        local pick = startGCD(h)
        for _, elapsed in ipairs({ 0.05, 0.40, 1.30, 1.51 }) do
            local key = pick(elapsed)
            assert.are.equal(37, h.ns.VirtualState.Power(0, h.ctl.now).lo)
            assert.are.equal("frostbolt", key)
        end
    end)

    it("switches to the instant finisher after an actual mana gain, and keeps it through the edge", function()
        local h = mage(37, { targetHealth = 15 })
        local pick = startGCD(h)
        assert.are.equal("frostbolt", pick(0.05))
        gainMana(h, 42)
        pick(0.50)
        assert.are.equal("fire_blast", h.Hekili.Engine.Output.Primary.rawName[1])
        assert.are.equal("fire_blast", pick(0.65))
        assert.are.equal("fire_blast", pick(1.51))
    end)

    it("still forecasts the Fire Blast finisher in the next slot", function()
        local h = mage(37, { targetHealth = 15, regen = 30 })
        local pick = startGCD(h)
        assert.are.equal("frostbolt", pick(0.05))
        assert.are.equal("fire_blast", h.Hekili.Engine.Output.Primary.recs[2].actionName)
    end)

    it("uses an observed free Fire Blast even with no mana", function()
        local h = mage(0, { targetHealth = 15, buffs = { [12536] = 1 } })
        local pick = startGCD(h)
        assert.are.equal("fire_blast", pick(0.05))
        assert.are.equal("fire_blast", pick(1.51))
    end)

    it("shows the moving fallback as soon as the current mana covers it", function()
        local h = mage(37, { moving = true })
        local pick = startGCD(h)
        assert.are_not.equal("fire_blast", pick(0.05))
        gainMana(h, 45)
        assert.are.equal("fire_blast", pick(0.75))
        assert.are.equal("fire_blast", pick(1.51))
    end)
end)
