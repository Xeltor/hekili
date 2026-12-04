local f = require("Forever.helpers.arcane_leveling")
local headless = require("Game.harness.headless")
local fakeLHV = require("Game.harness.fake_lhv")
local SECRET = require("Game.State.helpers.fake_api").SECRET

local function mage(wand, hiddenHealth)
    local H = f.mage(8, { 133, 143, 116, 205, 2136, 5019 }, {
        prepull = hiddenHealth ~= nil,
        range = 15,
        weapon = wand and { 11287, "Lesser Magic Wand", "INVTYPE_RANGEDRIGHT", 2, 19 } or nil,
        beforeLoad = function(h)
            h.ctl.ranged = { 1.2, 20, 26, 0, 0, 1 }
        end,
    })
    if not hiddenHealth then
        return H
    end

    local c = H.ctl
    local lhv = fakeLHV.new({
        now = function()
            return c.now
        end,
    })
    local major, minor = lhv:GetVersion()
    H.env.LibStub.libs[major], H.env.LibStub.minors[major] = lhv, minor
    c.unitHealth.target, c.unitHealthMax.target = SECRET, SECRET
    lhv:Push("health", "target", nil, hiddenHealth, 1000, c.now)
    f.pick(H, 0.3) -- Set up the band watch before entering combat.
    f.pick(H, 0.3) -- Let the watch prime on this target.
    c.unitCombat.target, c.exists.targettarget, c.unitIs.targettarget, c.threat.target = true, true, "player", 3
    c.combat = true
    H.Fire("PLAYER_REGEN_DISABLED")
    return H, lhv
end

local function send(H, spell, recipient, guid)
    H.Fire("UNIT_SPELLCAST_SENT", "player", recipient or "Unit", guid or "Cast-bolt", spell)
end

local function start(H, spell, duration)
    local finish = H.ctl.now + duration
    H.ctl.casting = { H.ctl.now * 1000, finish * 1000, spell = spell }
    H.Fire("UNIT_SPELLCAST_START", "player", "Cast-bolt", spell)
    return finish
end

local function launch(H, spell, finish)
    headless.frame(H, finish)
    H.ctl.casting = nil
    H.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-bolt", spell)
end

describe("Arcane leveling with a pending bolt", function()
    it("lets a lethal Fireball finish and land before offering Fire Blast again on a survivor", function()
        local H = mage(false)
        send(H, 143)
        local finish = start(H, 143, 2)
        H.ctl.unitHealth.target = 20
        assert.is_nil(f.pick(H))
        launch(H, 143, finish)
        assert.is_nil(f.pick(H, 0.1))
        headless.frame(H, finish + 15 / 24)
        H.ctl.unitHealth.target = 5
        H.Fire("UNIT_HEALTH", "target")
        H.Fire("UNIT_COMBAT", "target", "WOUND", "", 15, 4)
        assert.are.equal("fire_blast", f.pick(H))
    end)

    it("keeps Shoot available until Frostbolt starts and restores it when flight tracking expires", function()
        local H = mage(true)
        H.ctl.unitHealth.target = 20
        send(H, 205)
        assert.are.equal("shoot", f.pick(H))
        local finish = start(H, 205, 1.8)
        assert.is_nil(f.pick(H))
        launch(H, 205, finish)
        assert.is_nil(f.pick(H, 0.1))
        assert.are.equal("shoot", f.pick(H, 2))
    end)

    it("checks the actual cast rank and the selected recipient", function()
        local H = mage(false)
        local target = H.ctl.guid.target
        H.ctl.unitHealth.target = 20
        send(H, 116)
        start(H, 116, 1.5)
        assert.are.equal("fire_blast", f.pick(H))
        H.ctl.casting = nil
        H.Fire("UNIT_SPELLCAST_INTERRUPTED", "player", "Cast-bolt", 116)

        send(H, 205)
        local finish = start(H, 205, 1.8)
        H.ctl.guid.target = "Creature-0-0-0-0-999-2"
        H.Fire("PLAYER_TARGET_CHANGED")
        send(H, 205, nil, "Cast-queued")
        assert.are.equal("fire_blast", f.pick(H))
        H.ctl.guid.target = target
        H.Fire("PLAYER_TARGET_CHANGED")
        assert.is_nil(f.pick(H))
        launch(H, 205, finish)
        H.ctl.guid.target = "Creature-0-0-0-0-999-2"
        H.Fire("PLAYER_TARGET_CHANGED")
        assert.are.equal("fire_blast", f.pick(H))
    end)

    it("defers a speculative finisher with hidden health through pushback, then restores it on interrupt", function()
        local H = mage(false)
        H.ctl.unitHealth.target = SECRET
        H.Hekili.GetTTD = function()
            return 2
        end
        send(H, 116)
        start(H, 116, 1.5)
        assert.are.equal("frostbolt", f.pick(H))
        local cast = H.ctl.casting
        cast[1], cast[2] = cast[1] + 350, cast[2] + 350
        H.Fire("UNIT_SPELLCAST_DELAYED", "player", "Cast-bolt", 116)
        assert.are.equal("frostbolt", f.pick(H))
        H.ctl.casting = nil
        H.Fire("UNIT_SPELLCAST_INTERRUPTED", "player", "Cast-bolt", 116)
        f.pick(H) -- The display may hold the previous countdown for one update.
        assert.are.equal("fire_blast", f.pick(H))
    end)

    it("keeps a speculative Shoot cue deferred while a highest-rank Frostbolt is in flight", function()
        local H = mage(true)
        H.ctl.unitHealth.target = SECRET
        H.Hekili.GetTTD = function()
            return 3
        end
        assert.are.equal("shoot", f.pick(H))
        send(H, 205)
        local finish = start(H, 205, 1.8)
        assert.are.equal("frostbolt", f.pick(H))
        launch(H, 205, finish)
        assert.are.equal("frostbolt", f.pick(H, 0.1))
        assert.are.equal("shoot", f.pick(H, 2))
    end)

    it("waits through impact at 10% hidden health even before time to die is known", function()
        local H, lhv = mage(false, 92)
        H.Hekili.GetTTD = function()
            return 3600
        end
        assert.are.equal("frostbolt", f.pick(H))
        assert.are.equal(0.10, H.ns.Facade.TargetHealthUpperFraction())
        send(H, 143)
        local finish = start(H, 143, 2)
        assert.is_nil(f.pick(H))
        launch(H, 143, finish)
        assert.is_nil(f.pick(H, 0.1))
        headless.frame(H, finish + 15 / 24)
        lhv:Push("health", "target", nil, 15, 1000, H.ctl.now)
        H.Fire("UNIT_COMBAT", "target", "WOUND", "", 77, 4)
        assert.are.equal("fire_blast", f.pick(H, 0.3))
    end)

    it("keeps the normal filler above the band threshold, with a long lifetime, or on a downrank", function()
        for _, case in ipairs({ { 102, 2, 205 }, { 92, 12, 205 }, { 92, 2, 116 } }) do
            local H = mage(false, case[1])
            H.Hekili.GetTTD = function()
                return case[2]
            end
            local spell = case[3]
            send(H, spell)
            start(H, spell, 1.8)
            assert.are.equal("frostbolt", f.pick(H))
        end
    end)
end)
