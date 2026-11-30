local feral = require("Forever.helpers.feral_pve")
local headless = require("Game.harness.headless")
local SECRET = require("Game.State.helpers.fake_api").SECRET

local function aura(c, unit, id)
    c.auras[unit] = {
        HARMFUL = { { spellId = id, sourceUnit = "party2", duration = 20, expirationTime = c.now + 20 } },
        HELPFUL = {},
    }
end

local function pull(spec, adjust, known)
    return feral.druid({
        spec = spec,
        level = 40,
        form = "bear_form",
        instance = "party",
        group = 5,
        role = "TANK",
        combat = true,
        swaps = true,
        rage = 0,
        plate = true,
        plateDistance = 24,
        known = known or { 5487, 6795, 6807, 770 },
        setup = function(H, c)
            c.exists.party1, c.isPlayer.party1, c.groupRoles.party1 = true, true, "HEALER"
            c.exists.nameplate1target, c.unitIs.nameplate1target, c.inParty.nameplate1target = true, "party1", true
            c.threat.nameplate1, c.level.nameplate1 = 0, 40
            H.ns.getNumberTargets = function()
                return 2, 2
            end
            if adjust then
                adjust(H, c)
            end
        end,
    })
end

local function land(H)
    local c = H.ctl
    c.unitIs.target, c.unitIs.nameplate1 = "nameplate1", "target"
    c.guid.target, c.threat.target, c.distance.target = c.guid.nameplate1, c.threat.nameplate1, c.distance.nameplate1
    c.unitIs.targettarget, c.inParty.targettarget = "party1", true
    c.auras.target.HARMFUL = c.auras.nameplate1 and c.auras.nameplate1.HARMFUL or {}
    H.Fire("PLAYER_TARGET_CHANGED")
    H.Fire("UNIT_AURA", "target")
    assert(headless.cycle(H, c.now + 0.25))
    assert.are.same({}, H.errors)
    return H.Hekili.Engine.Output.Primary.recs[1]
end

describe("Bear ranged threat pickups", function()
    for _, spec in ipairs({ "Guardian", "Feral" }) do
        it("offers Faerie Fire after tabbing to a loose ranged enemy in " .. spec, function()
            local key, out, H = pull(spec)
            assert.are.equal("recover_threat", key)
            assert.are.equal("cycle", out.recs[1].indicator)
            H.Hekili.Engine.TargetSwapShown("Primary", out.recs[1])
            local rec = land(H)
            assert.are.equal("faerie_fire", rec.actionName)
            assert.are.equal(0, rec.time)
            assert.are_not.equal("cycle", rec.indicator)
        end)
    end

    it("requires usable range and a missing, applicable Faerie Fire on that loose mob", function()
        for _, reason in ipairs({
            "covered",
            "controlled",
            "hidden aura",
            "far",
            "disabled",
            "cooldown",
            "blocked",
            "other tank",
        }) do
            local key = pull("Guardian", function(H, c)
                if reason == "covered" then
                    aura(c, "nameplate1", 9907) -- another Druid's higher rank
                elseif reason == "controlled" then
                    aura(c, "nameplate1", 118)
                elseif reason == "hidden aura" then
                    aura(c, "nameplate1", SECRET)
                elseif reason == "far" then
                    c.distance.nameplate1 = 31
                elseif reason == "disabled" then
                    H.Hekili.Engine.settings.specs[H.Hekili.State.spec.id].abilities.faerie_fire.disabled = true
                elseif reason == "cooldown" then
                    c.cooldown[770] = { isActive = true, isOnGCD = false, startTime = c.now, duration = 6 }
                    H.Fire("SPELL_UPDATE_COOLDOWN")
                elseif reason == "blocked" then
                    local blocked = H.ns.Facade.DebuffBlocked
                    H.ns.Facade.DebuffBlocked = function(spell, now, guid)
                        return spell == "faerie_fire" and guid == c.guid.nameplate1 or blocked(spell, now, guid)
                    end
                else
                    c.groupRoles.party1 = "TANK"
                end
            end)
            assert.are_not.equal("recover_threat", key, reason)
        end
        assert.are_not.equal("recover_threat", (pull("Guardian", nil, { 5487, 6795, 6807 })))
    end)

    it("keeps melee range and taunt immunity attached to the same loose add", function()
        local key = pull("Guardian", function(H, c)
            aura(c, "nameplate1", 9907) -- this ranged mob is tauntable but already has the armor debuff
            c.exists.nameplate2, c.guid.nameplate2, c.distance.nameplate2 = true, "Creature-3", 3
            c.unitCombat.nameplate2, c.threat.nameplate2, c.level.nameplate2 = true, 0, 40
            c.exists.nameplate2target, c.unitIs.nameplate2target = true, "party1"
            H.Fire("NAME_PLATE_UNIT_ADDED", "nameplate2")
            local immune = H.ns.Facade.DebuffImmunity
            H.ns.Facade.DebuffImmunity = function(spell, guid, now)
                return spell == "growl" and guid == c.guid.nameplate2 or immune(spell, guid, now)
            end
        end)
        assert.are_not.equal("recover_threat", key)
    end)

    it("rejects a ranged landing that gained another Druid's Faerie Fire after the cue", function()
        local key, out, H = pull("Guardian")
        assert.are.equal("recover_threat", key)
        H.Hekili.Engine.TargetSwapShown("Primary", out.recs[1])
        aura(H.ctl, "nameplate1", 778)
        land(H)
        assert.are.equal("cycle_previous", H.Hekili.Engine.Output.status.targetNavigation)
        assert.are.equal(0, out.count)
    end)

    it("finds a distinct loose plate whose index matches the held enemy's opaque memory key", function()
        local key = pull("Guardian", function(H, c)
            -- Plate turnover makes stable identity 1 belong to nameplate2; the loose add is nameplate1.
            local facade = H.ns.Facade
            c.exists.nameplate2, c.guid.nameplate2, c.distance.nameplate2 = true, SECRET, 3
            c.unitCombat.nameplate2, c.threat.nameplate2, c.unitIs.nameplate2 = true, 3, "target"
            c.exists.nameplate2target, c.unitIs.nameplate2target = true, "player"
            c.guid.target, c.unitIs.target = SECRET, "nameplate2"
            H.Fire("NAME_PLATE_UNIT_ADDED", "nameplate2")
            H.Fire("PLAYER_TARGET_CHANGED")
            facade.TargetMemoryKey = function()
                return 1
            end
            facade.TargetMemoryPlate = function(id)
                return id == 1 and "nameplate2" or nil
            end
            facade.TargetMemoryGeneration = function()
                return 1
            end
        end)
        assert.are.equal("recover_threat", key)
    end)
end)
