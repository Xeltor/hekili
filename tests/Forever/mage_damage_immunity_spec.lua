local headless = require("Game.harness.headless")
local leveling = require("Forever.helpers.arcane_leveling")
local mageWorld = require("Forever.helpers.mage_world")
local SECRET = require("Game.State.helpers.fake_api").SECRET

local TARGET = "Creature-0-0-0-0-999-000001"

local function engagedMage(world, known, movement)
    local character = world.character()
    character.known = known
    character.power.value = character.power.max
    local H = headless.new({
        character = character,
        pack = world.PACK,
        beforeLoad = movement and function(h)
            h.env.GetUnitSpeed = function(unit)
                return unit == "player" and movement.moving and 7 or 0, 7, 7, 4.72
            end
        end,
    })
    assert.are.same({}, H.loadErrors)
    local ctl = H.ctl
    ctl.guid.target = TARGET
    ctl.distance.target = 20
    ctl.level.target = character.level
    ctl.unitHealth.player, ctl.unitHealthMax.player = 1000, 1000
    ctl.unitHealth.target, ctl.unitHealthMax.target = 1000, 1000
    ctl.unitCombat.target = true
    H.Fire("PLAYER_TARGET_CHANGED")
    ctl.combat = true
    H.Fire("PLAYER_REGEN_DISABLED")
    assert.is_true(H.Hekili.Engine.Subscribe("Primary", function() end))
    return H
end

local function castToImpact(H, spell, castTime, travelTime)
    local ctl = H.ctl
    local start = ctl.now
    local cast = "Cast-immunity-" .. spell
    H.Fire("UNIT_SPELLCAST_SENT", "player", "Unit", cast, spell)
    if castTime > 0 then
        ctl.casting = { start * 1000, (start + castTime) * 1000 }
        H.Fire("UNIT_SPELLCAST_START", "player", cast, spell)
        headless.frame(H, start + castTime)
        ctl.casting = nil
    end
    H.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", cast, spell)
    headless.frame(H, start + castTime + travelTime)
end

local function immuneCast(H, spell, castTime, travelTime, school)
    castToImpact(H, spell, castTime, travelTime)
    H.Fire("UNIT_COMBAT", "target", "IMMUNE", "", 0, school)
end

local function apprentice()
    local H = leveling.mage(8, { 133, 143, 116, 205 })
    H.ctl.guid.target = TARGET
    H.Fire("PLAYER_TARGET_CHANGED")
    assert.are.equal("frostbolt", leveling.pick(H))
    return H
end

describe("Mage damage immunity recommendations", function()
    it("uses a learned Fireball after an attributed Frostbolt immunity and resets for another target", function()
        local H = apprentice()

        castToImpact(H, 205, 1.8, 20 / 28)
        H.Fire("UNIT_COMBAT", "target", "IMMUNE", "", SECRET, 16)
        local nextSpell, recommendation = leveling.pick(H, 1.6)
        assert.are.equal("fireball", nextSpell)
        assert.are.equal(143, recommendation.actionID)

        local immune = H.ns.Facade.DamageImmunity
        local guid = H.ctl.guid.target
        assert.is_truthy(immune("frostbolt", H.ctl.now, guid))
        assert.are.same({ false, "immune spell" }, { H.Hekili.State:IsUsable("frostbolt_rank_1") })
        assert.is_nil(immune("fireball", H.ctl.now, guid))

        H.ctl.guid.target = "Creature-0-0-0-0-999-000002"
        H.Fire("PLAYER_TARGET_CHANGED")
        assert.are.equal("frostbolt", leveling.pick(H))
    end)

    for _, result in ipairs({
        { "MISS", 16, "an ordinary miss" },
        { "RESIST", 16, "a full resist" },
        { "IMMUNE", 4, "immunity in a different school" },
        { "IMMUNE", SECRET, "immunity with a hidden school" },
    }) do
        it("continues to suggest Frostbolt after " .. result[3], function()
            local H = apprentice()
            castToImpact(H, 205, 1.8, 20 / 28)
            H.Fire("UNIT_COMBAT", "target", result[1], "", 0, result[2])
            assert.are.equal("frostbolt", leveling.pick(H, 1.6))
        end)
    end

    it("does not assign a crowded target's same-school immunity to the Mage", function()
        local H = apprentice()
        H.Fire("UNIT_COMBAT", "target", "WOUND", "", 50, 8)
        immuneCast(H, 205, 1.8, 20 / 28, 16)
        assert.are.equal("frostbolt", leveling.pick(H, 1.6))
    end)

    it("backs off Frost damage after two distinct spells are immune and leaves mixed-target AoE eligible", function()
        local H = engagedMage(mageWorld.Frost, { 116, 10181, 1240047, 10161, 10151 })
        local ctl = H.ctl
        local immune = H.ns.Facade.DamageImmunity
        local guid = ctl.guid.target
        assert.are.equal("frostbolt", leveling.pick(H))

        immuneCast(H, 10181, 2.5, 20 / 28, 16)
        assert.are.equal("fireball", leveling.pick(H, 1.6))
        assert.are.equal("immune spell", immune("frostbolt", ctl.now, guid))
        assert.is_nil(immune("ice_lance", ctl.now, guid))
        assert.is_nil(immune("cone_of_cold", ctl.now, guid, true))

        castToImpact(H, 1240047, 0, 20 / 38)
        H.Fire("UNIT_COMBAT", "target", "WOUND", "IMMUNE", 0, 16)
        assert.are.equal("fireball", leveling.pick(H, 1.6))
        assert.are.equal("immune damage school", immune("cone_of_cold", ctl.now, guid, true))
        assert.is_nil(immune("cone_of_cold", ctl.now, guid, false))
        assert.is_nil(immune("ice_barrier", ctl.now, guid, true))

        assert.are.equal("frostbolt", leveling.pick(H, 12))
    end)

    it("falls back from Fire to a learned Frost spell and resumes Fire after damage lands", function()
        local movement = { moving = false }
        local H = engagedMage(mageWorld.Fire, { 10207, 10151, 10181, 1240047 }, movement)
        assert.are.equal("scorch", leveling.pick(H))

        immuneCast(H, 10207, 1.5, 0.01, 4)
        assert.are.equal("fireball", leveling.pick(H, 1.6))

        immuneCast(H, 10151, 3, 20 / 24, 4)
        assert.are.equal("frostbolt", leveling.pick(H, 1.6))

        movement.moving = true
        assert.are.equal("ice_lance", leveling.pick(H))
        movement.moving = false

        H.Fire("UNIT_COMBAT", "target", "HEAL", "", 50, 4)
        H.Fire("UNIT_COMBAT", "target", "WOUND", "ABSORB", 0, 4)
        assert.are.equal("frostbolt", leveling.pick(H))

        H.Fire("UNIT_COMBAT", "target", "WOUND", "CRITICAL", SECRET, 4)
        assert.are.equal("scorch", leveling.pick(H))
    end)

    it("falls back from Arcane to a learned and in-range Fireball", function()
        local H = engagedMage(mageWorld.Arcane, { 1326082, 1239700, 10151 })
        assert.are.equal("arcane_wrath", leveling.pick(H))

        immuneCast(H, 1326082, 3.5, 20 / 24, 64)
        assert.are.equal("arcane_blast", leveling.pick(H, 1.6))

        immuneCast(H, 1239700, 1.5, 0.01, 64)
        H.ctl.distance.target = 36
        assert.is_nil(leveling.pick(H, 1.6))

        H.ctl.distance.target = 20
        assert.are.equal("fireball", leveling.pick(H))
    end)
end)
