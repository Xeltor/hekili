local assert = require("luassert")
local headless = require("Game.harness.headless")
local arcane = require("Forever.helpers.mage_world").Arcane

local function mage(level, known, o)
    o = o or {}
    local character = arcane.character()
    character.level, character.known, character.talents = level, known, o.talents or {}
    character.instanceType, character.race = o.instance or "none", o.race or "Human"
    character.power.max, character.power.value = o.maxMana or 2000, o.mana or o.maxMana or 2000
    character.items = { [18] = o.weapon }
    character.ranges[5019] = { 0, 30 }

    local H = headless.new({
        character = character,
        pack = arcane.PACK,
        beforeLoad = function(h)
            if o.targetSpeed or o.moving then
                h.env.GetUnitSpeed = function(unit)
                    local speed = unit == "target" and o.targetSpeed or unit == "player" and o.moving and 7
                    return speed or 0, 7, 7, 4.72
                end
            end
            if o.beforeLoad then
                o.beforeLoad(h)
            end
        end,
    })
    assert.are.same({}, H.loadErrors)
    local ctl = H.ctl
    ctl.exists.target, ctl.distance.target = not o.noTarget, o.range or 20
    ctl.level.target, ctl.classification = o.boss and -1 or level, o.boss and "worldboss" or o.kind or "normal"
    ctl.isPlayer.target, ctl.friendly.target, ctl.dead.target = o.playerTarget, o.friendly, o.dead
    ctl.groupMembers = o.group or 0
    ctl.unitHealth.player, ctl.unitHealthMax.player = 1000, 1000
    ctl.unitHealth.target, ctl.unitHealthMax.target = o.targetHealth or 1000, 1000
    ctl.unitCombat.target = not o.prepull and not o.idleTarget and not o.noTarget
    ctl.exists.targettarget = ctl.unitCombat.target
    if ctl.unitCombat.target then
        local victim = o.targetVictim or "player"
        ctl.unitIs.targettarget, ctl.inParty.targettarget = victim, victim:match("^party") ~= nil
        ctl.threat.target = victim == "player" and 3 or 0
    end
    if o.weapon then
        ctl.usable[5019] = { true, false }
    end
    for id, count in pairs(o.buffs or {}) do
        local rows = ctl.auras.player.HELPFUL
        rows[#rows + 1] = { spellId = id, applications = count, expirationTime = ctl.now + 15, sourceUnit = "player" }
    end
    H.Fire("PLAYER_TARGET_CHANGED")
    H.Fire("UNIT_AURA", "player")
    assert(headless.cycle(H, ctl.now + 0.2))
    if not o.prepull then
        ctl.combat = true
        H.Fire("PLAYER_REGEN_DISABLED")
    end
    assert.is_true(H.Hekili.Engine.Subscribe("Primary", function() end))
    return H
end

local function pick(H, delay)
    assert(headless.cycle(H, H.ctl.now + (delay or 0.2)))
    assert.are.same({}, H.errors)
    local out = H.Hekili.Engine.Output.Primary
    if out.count > 0 then
        return out.recs[1].actionName, out.recs[1]
    end
    return nil
end

return { mage = mage, pick = pick }
