local fixture = require("Forever.helpers.arcane_leveling")
local SECRET = require("Game.State.helpers.fake_api").SECRET

local function wandMage()
    return fixture.mage(24, { 116, 205, 837, 5019 }, {
        mana = 100,
        range = 15,
        weapon = { 11287, "Lesser Magic Wand", "INVTYPE_RANGEDRIGHT", 2, 19 },
        beforeLoad = function(h)
            h.ctl.regen[0] = { 0, 0 }
            h.ctl.ranged = { 1.2, 20, 26, 0, 0, 1 }
        end,
    })
end

-- Feed the same observed resource band as the in-game mana bar. Neither Frostbolt rank returns
-- a positive usability or low-mana answer, so the buttons provide no narrower evidence.
local function observeMana(H, low, high)
    local vs, internal = H.ns.VirtualState, H.ns.VirtualStateInternal
    local slot = internal.res.slotOf[0]
    H.ctl.power[0] = SECRET
    H.ctl.now = H.ctl.now + 1
    local stamp = H.ctl.now
    internal.Fold(stamp - 1e-9)
    internal.bandT[slot], internal.bandShows[slot] = stamp, 0.17
    internal.Sources.Direct(vs.Obs.Band, stamp, slot, low, high)
    vs.Drain(stamp)
end

describe("Arcane leveling mana handoff", function()
    it("lets a running wand give way to a guaranteed Rank 1 while full-rank affordability is uncertain", function()
        local H = wandMage()
        H.Fire("START_AUTOREPEAT_SPELL")
        observeMana(H, 27, 57)
        local key, rec = fixture.pick(H, 0.01)
        local mana = H.ns.VirtualState.Power(0, H.ctl.now)
        assert.is_true(mana.lo >= 25 and mana.lo < 50 and mana.hi >= 50)
        assert.are.equal("frostbolt_rank_1", key)
        assert.are.equal(116, rec.actionID)

        observeMana(H, 60, 70)
        key, rec = fixture.pick(H, 0.01)
        assert.are.equal("frostbolt", key)
        assert.are.equal(837, rec.actionID)
    end)

    it("keeps using the upper mana bound to decide when to start an out-of-mana wand", function()
        local H = wandMage()
        observeMana(H, 4, 57)
        local key = fixture.pick(H, 0.01)
        local mana = H.ns.VirtualState.Power(0, H.ctl.now)
        assert.is_true(mana.lo < 25 and mana.hi >= 50)
        assert.are_not.equal("shoot", key)
        H.ctl.usable[837] = { false, true }
        H.Fire("SPELL_UPDATE_USABLE")
        assert.are.equal("shoot", fixture.pick(H, 0.2))
    end)
end)
