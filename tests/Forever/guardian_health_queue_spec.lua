local F = require("Forever.helpers.feral_pve")
local headless = require("Game.harness.headless")
local SECRET = require("Game.State.helpers.fake_api").SECRET

local actions = {
    frenzied_regeneration = { percent = 19, spell = 22842 },
    healthstone = { percent = 33, item = 5512, name = "Minor Healthstone", icon = 538745 },
    healing_potion = { percent = 41, item = 118, name = "Minor Healing Potion", icon = 134829 },
    barkskin = { percent = 67, spell = 22812 },
}

local function bear(spec, initialHealth, only)
    local known = { 5487, 6807 } -- Bear Form and Maul
    for key, action in pairs(actions) do
        if action.spell and (not only or only == key) then
            known[#known + 1] = action.spell
        end
    end
    local _, _, H = F.druid({
        spec = spec,
        level = 60,
        known = known,
        form = "bear_form",
        rage = 30,
        combat = true,
        instance = "party",
        group = 5,
        role = "TANK",
        health = initialHealth,
        setup = function(H, ctl)
            local settings = H.Hekili.DB.profile.specs[H.Hekili.State.spec.id].settings
            for key, action in pairs(actions) do
                settings[key .. "_health"] = action.percent
                if action.item and (not only or key == only) then
                    ctl.itemCount[action.item] = 1
                    ctl.items[action.item] = { action.name, icon = action.icon }
                end
            end
            H.Fire("BAG_UPDATE_DELAYED")
        end,
    })
    return H
end

local function read(H)
    assert(headless.cycle(H, H.ctl.now + 0.25))
    assert.are.same({}, H.errors)
    return H.Hekili.Engine.Output.Primary
end

local function setHealth(H, health)
    H.ctl.unitHealth.player = health
    H.Fire("UNIT_HEALTH", "player")
    return read(H)
end

local function checkQueue(out)
    for i = 1, out.count do
        local key = out.recs[i].actionName
        assert.is_nil(actions[key], key)
    end
end

local function checkCues(out, enabled)
    local thresholds = {}
    for i = 1, out.healthCues.n do
        local cue = out.healthCues[i]
        thresholds[cue.action] = cue.percent
    end
    for key, action in pairs(actions) do
        assert.are.equal(enabled and action.percent or nil, thresholds[key], key)
    end
end

describe("Druid tank health recommendations on Primary", function()
    for _, spec in ipairs({ "Guardian", "Feral" }) do
        it("uses configured health cues for " .. spec .. " in Bear Form even with a held low health band", function()
            local H = bear(spec, SECRET)
            local function hidden()
                assert.is_nil(H.ns.Facade.PlayerHealthFraction())
                local out = read(H)
                checkQueue(out)
                checkCues(out, true)
            end
            hidden()
            local facade, belief = H.ns.Facade, H.ns.VirtualState
            local previousHealth, previousKnown = belief.Health, facade.Known
            local held = { lo = 0.1, hi = 0.11, est = 0.105, conf = 1, basis = "observed" }
            belief.Health = function(unit, now)
                if unit == "player" then
                    return held
                end
                return previousHealth(unit, now)
            end
            facade.Known = function(kind, ...)
                if kind == facade.KNOWN_HEALTH then
                    return true
                end
                return previousKnown(kind, ...)
            end
            hidden()
            H.ctl.healthPlain = true
            checkQueue(setHealth(H, 1000))
            H.Hekili:FireToggle("defensives", "off")
            local out = setHealth(H, SECRET)
            checkQueue(out)
            checkCues(out, false)
        end)
    end

    for key, action in pairs(actions) do
        it("recommends " .. key .. " when directly readable Guardian health crosses its slider", function()
            local H = bear("Guardian", 1000, key)
            local above = setHealth(H, action.percent * 10 + 1)
            checkQueue(above)
            local atCutoff = setHealth(H, action.percent * 10)
            assert.is_true(atCutoff.count > 0)
            assert.are.equal(key, atCutoff.recs[1].actionName)
            assert.are.equal(0, atCutoff.recs[1].time)
            H.Hekili:FireToggle("defensives", "off")
            checkQueue(read(H))
        end)
    end
end)
