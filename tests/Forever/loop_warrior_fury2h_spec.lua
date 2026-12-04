-- tests/Forever/loop_warrior_fury2h_spec.lua: the Fury 2H (wowsims.com) 20-fight gate at level 60 (#loop; RP-WAR, the
-- new pack at a4bb3482df), run the simulator's sustained priority on fury_gate's two-hander.
local fury_gate = require("Forever.helpers.fury_gate")
local pack_gate = require("Forever.helpers.pack_gate")

describe("the headless Fury 2H gate, 20 fights #loop", function()
    it("Fury 2H sustained, level 60, one mob, 20 fights of up to 3 minutes", function()
        local C = fury_gate.raidContext(fury_gate.content(60, true))
        -- Begin outside melee so the chosen gap closer must meet its range requirement.
        C.WORLD = setmetatable({ distance = 12 }, { __index = C.WORLD })
        local r, line = pack_gate.solo("Fury 2H L60", C, 20)
        assert.is_true(r.focus > 0, "no flagged line ran: " .. line)
        assert.is_true((r.pressedBy.charge or 0) > 0, "the sustained opener uses Charge")
    end)
end)
