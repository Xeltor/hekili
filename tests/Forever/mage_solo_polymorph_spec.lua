local headless = require("Game.harness.headless")
local leveling = require("Forever.helpers.arcane_leveling")
local mageWorld = require("Forever.helpers.mage_world")
local SECRET = require("Game.State.helpers.fake_api").SECRET

local FIRST = "nameplate1"
local EXTRA = "nameplate2"
local SHEEP = "polymorph_rank_1"

local function addDebuff(ctl, unit, id)
    local auras = ctl.auras[unit]
    auras.HARMFUL[#auras.HARMFUL + 1] = {
        spellId = id,
        sourceUnit = "player",
        expirationTime = ctl.now + 20,
        duration = 20,
        applications = 1,
    }
end

local function selectEnemy(H, plate)
    local c = H.ctl
    if c.unitIs.target then
        c.unitIs[c.unitIs.target] = nil
    end
    c.unitIs.target, c.unitIs[plate] = plate, "target"
    c.guid.target, c.distance.target = c.guid[plate], c.distance[plate]
    c.unitCombat.target, c.threat.target = c.unitCombat[plate], c.threat[plate]
    c.exists.targettarget, c.unitIs.targettarget = c.exists[plate .. "target"], c.unitIs[plate .. "target"]
    c.creature.target, c.level.target = c.creature[plate], c.level[plate]
    c.isPlayer.target, c.friendly.target, c.dead.target = c.isPlayer[plate], c.friendly[plate], c.dead[plate]
    c.auras.target.HARMFUL = c.auras[plate].HARMFUL
    H.Fire("PLAYER_TARGET_CHANGED")
    H.Fire("UNIT_AURA", "target")
end

local function pull(options)
    options = options or {}
    local world = options.world or mageWorld.Arcane
    local character = world.character()
    character.instanceType = options.instance or "none"
    character.level = 24
    character.known = options.known or { 118, 12824, 133, 8400, 116, 837, 120 }
    character.power.value = options.mana or character.power.max
    character.ranges[118], character.ranges[12824] = { 0, 30 }, { 0, 30 }
    local H = headless.new({
        character = character,
        pack = world.PACK,
        beforeLoad = function(h)
            h.ctl.cvars.nameplateShowAll, h.ctl.cvars.nameplateShowEnemies = "1", "1"
            h.ctl.regen[0] = { 0, 0 }
            h.env.GetUnitSpeed = function(unit)
                return unit == "player" and options.moving and 7 or 0, 7, 7, 4.72
            end
        end,
    })
    assert.are.same({}, H.loadErrors)

    local c = H.ctl
    c.groupMembers, c.inGroup = options.group or 0, options.group ~= nil
    c.unitHealth.player, c.unitHealthMax.player = 1000, 1000
    c.unitHealth.target, c.unitHealthMax.target = 1000, 1000
    local spec = H.Hekili.Engine.settings.specs[H.Hekili.State.spec.id]
    spec.cycle = options.swaps ~= false
    for i, plate in ipairs({ FIRST, EXTRA }) do
        local victim = plate .. "target"
        c.guid[plate] = "Creature-0-0-0-0-598-00000" .. i
        c.exists[plate], c.exists[victim] = true, true
        c.unitCombat[plate], c.unitIs[victim], c.threat[plate] = true, "player", 3
        c.creature[plate], c.level[plate], c.distance[plate] = "humanoid", character.level, 8
        c.auras[plate] = { HELPFUL = {}, HARMFUL = {} }
    end
    if options.adjust then
        options.adjust(c)
    end
    H.Fire("NAME_PLATE_UNIT_ADDED", FIRST)
    selectEnemy(H, FIRST)
    assert(headless.cycle(H, c.now + 0.2))
    c.combat = true
    H.Fire("PLAYER_REGEN_DISABLED")
    if c.exists[EXTRA] then
        H.Fire("NAME_PLATE_UNIT_ADDED", EXTRA)
    end
    assert.is_true(H.Hekili.Engine.Subscribe("Primary", function() end))
    return H
end

local function showSwap(H)
    local key, rec = leveling.pick(H)
    assert.are.equal(SHEEP, key)
    assert.are.equal("cycle", rec.indicator)
    H.Hekili.Engine.TargetSwapShown("Primary", rec)
end

describe("Solo Mage extra-pull Polymorph", function()
    for _, name in ipairs({ "Arcane", "Fire", "Frost", "Frostfire" }) do
        it("suggests switching to an extra attacker and recommends Rank 1 in " .. name, function()
            local H = pull({
                world = mageWorld[name],
                adjust = function(c)
                    c.creature[FIRST] = "undead"
                end,
            })
            showSwap(H)
            selectEnemy(H, EXTRA)

            local key, rec = leveling.pick(H)
            assert.are.equal(SHEEP, key)
            assert.are.equal(118, rec.actionID)
            assert.are_not.equal("cycle", rec.indicator)
        end)
    end

    it("keeps damage off the sheep and resumes on the original attacker", function()
        local H = pull({ world = mageWorld.Frost })
        showSwap(H)
        selectEnemy(H, EXTRA)
        assert.are.equal(SHEEP, (leveling.pick(H)))
        addDebuff(H.ctl, EXTRA, 1320379)
        H.Fire("UNIT_AURA", "target")

        assert.is_nil(leveling.pick(H))
        selectEnemy(H, FIRST)
        assert.are.equal("frostbolt", (leveling.pick(H)))
        local usable, reason = H.Hekili.State:IsUsable("cone_of_cold")
        assert.is_false(usable)
        assert.are.equal("would break Polymorph", reason)
    end)

    it("keeps the Polymorph handoff when a cast on the original attacker is finishing", function()
        local H = pull()
        showSwap(H)
        local c = H.ctl
        c.casting = { c.now * 1000, (c.now + 1.5) * 1000, spell = 837 }
        H.Fire("UNIT_SPELLCAST_START", "player", "Cast-frostbolt", 837)
        selectEnemy(H, EXTRA)

        local key, rec = leveling.pick(H)
        assert.are.equal(SHEEP, key)
        assert.are_not.equal("cycle", rec.indicator)
        assert.is_true(rec.time > 0)
        assert.are.equal(SHEEP, (leveling.pick(H)))

        c.casting = nil
        H.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-frostbolt", 837)
        key, rec = leveling.pick(H, 1.5)
        assert.are.equal(SHEEP, key)
        assert.are_not.equal("cycle", rec.indicator)
    end)

    it("keeps area damage usable when sheep tracking is unavailable and no sheep is observed", function()
        local H = pull({ world = mageWorld.Frost, swaps = false })
        H.ns.Facade.DebuffCount = function() end
        leveling.pick(H)
        assert.is_true(H.Hekili.State:IsUsable("cone_of_cold"))
    end)

    it("rechecks the add's eligibility when the player follows the cue", function()
        local H = pull()
        showSwap(H)
        addDebuff(H.ctl, EXTRA, 8400)
        selectEnemy(H, EXTRA)

        assert.are_not.equal(SHEEP, (leveling.pick(H)))
        selectEnemy(H, FIRST)
        assert.are_not.equal(SHEEP, (leveling.pick(H)))
    end)

    it("keeps fighting the last attacker if the original enemy drops out", function()
        local H = pull()
        showSwap(H)
        H.ctl.unitCombat[FIRST] = false
        selectEnemy(H, EXTRA)
        assert.are_not.equal(SHEEP, (leveling.pick(H)))
    end)

    for _, case in ipairs({
        { "target swaps are off", { swaps = false } },
        { "the Mage is grouped", { group = 2 } },
        { "the Mage is in an instance", { instance = "party" } },
        { "the Mage has not learned the spell", { known = { 116 } } },
        { "mana cannot cover rank one", { mana = 50 } },
        { "the Mage is moving", { moving = true } },
        {
            "there is only one attacker",
            {
                adjust = function(c)
                    c.exists[EXTRA] = false
                end,
            },
        },
        {
            "the extra enemy is idle",
            {
                adjust = function(c)
                    c.unitCombat[EXTRA] = false
                end,
            },
        },
        {
            "the extra enemy is attacking someone else",
            {
                adjust = function(c)
                    c.unitIs[EXTRA .. "target"] = "party1"
                end,
            },
        },
        {
            "the extra enemy is immune by creature type",
            {
                adjust = function(c)
                    c.creature[EXTRA] = "undead"
                end,
            },
        },
        {
            "the extra enemy is out of range",
            {
                adjust = function(c)
                    c.distance[EXTRA] = 31
                end,
            },
        },
        {
            "the extra enemy's range is hidden",
            {
                adjust = function(c)
                    c.distance[EXTRA] = SECRET
                end,
            },
        },
        {
            "the extra enemy's identity is hidden",
            {
                adjust = function(c)
                    c.guid[EXTRA] = SECRET
                end,
            },
        },
        {
            "the extra enemy already has a DoT",
            {
                adjust = function(c)
                    addDebuff(c, EXTRA, 412538)
                end,
            },
        },
        {
            "an enemy is already sheeped",
            {
                adjust = function(c)
                    addDebuff(c, EXTRA, 1324187)
                end,
            },
        },
    }) do
        it("holds Polymorph when " .. case[1], function()
            local H = pull(case[2])
            assert.are_not.equal(SHEEP, (leveling.pick(H)))
        end)
    end
end)
