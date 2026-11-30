local fixture = require("Forever.helpers.protection_leveling")
local SECRET = require("Game.State.helpers.fake_api").SECRET

local RECKLESS, GORE, GORE_BUFF = 1329555, 1323967, 1323969
local HOWL = 12323

local function fight(rage, options)
    options.pack, options.classification = "Fury (wowsims.com)", options.classification or "normal"
    options.form = options.form or 3
    return fixture.warrior(34, rage, options)
end

local function cue(H, action)
    local cues = H.Hekili.Engine.Output.Primary.healthCues
    for i = 1, cues.n do
        if cues[i].action == action then
            return cues[i]
        end
    end
end

local function health(H, value)
    H.ctl.unitHealth.player = value
    H.Fire("UNIT_HEALTH", "player")
    return fixture.read(H, 0.2)
end

local function drinker(H, active)
    H.ctl.auras.player.HELPFUL[2] = active and { spellId = GORE_BUFF, expirationTime = H.ctl.now + 8, applications = 3 }
        or nil
    H.Fire("UNIT_AURA", "player")
end

local function retreat(rage, options)
    options.distance, options.autoAttack = 8, false
    options.beforeLoad = function(h)
        h.env.GetUnitSpeed = function(unit)
            return (unit == "player" and options.moving ~= false) and 7 or 0, 7, 7, 4.72
        end
    end
    local H = fight(rage, options)
    H.ctl.known[5246] = true
    H.ctl.ranges[5246] = { 0, 10 }
    if options.talents and options.talents[HOWL] then
        H.ctl.known[HOWL] = true
    end
    H.Fire("SPELLS_CHANGED")
    H.Fire("PLAYER_STARTED_MOVING")
    return H
end

describe("Fury's health-dependent field recommendations", function()
    it("uses the configured consumable thresholds through hidden, held and directly readable health", function()
        local H = fight(40, { health = SECRET, potion = true })
        H.ctl.itemCount[5512] = 1
        H.ctl.items[5512] = { "Minor Healthstone", icon = 538745 }
        H.Fire("BAG_UPDATE_DELAYED")
        local spec = H.Hekili.State.spec.id
        assert.is_true(H.ns.SetSpecSetting(spec, "healthstone_health", 21))
        assert.is_true(H.ns.SetSpecSetting(spec, "healing_potion_health", 43))
        local function hidden()
            fixture.read(H, 0.2)
            assert.are.equal(21, cue(H, "healthstone").percent)
            assert.are.equal(43, cue(H, "healing_potion").percent)
            local out = H.Hekili.Engine.Output.Primary
            for i = 1, out.count do
                assert.are_not.equal("healthstone", out.recs[i].actionName)
                assert.are_not.equal("healing_potion", out.recs[i].actionName)
            end
        end
        hidden()
        local facade, belief = H.ns.Facade, H.ns.VirtualState
        local known, previous = facade.Known, belief.Health
        local held = { lo = 0.1, hi = 0.11, est = 0.105, conf = 1, basis = "observed" }
        belief.Health = function(unit, now)
            if unit == "player" then
                return held
            end
            return previous(unit, now)
        end
        facade.Known = function(kind, ...)
            if kind == facade.KNOWN_HEALTH then
                return true
            end
            return known(kind, ...)
        end
        hidden()
        local first = health(H, 1000)
        assert.is_true(first ~= "healthstone" and first ~= "healing_potion")
        assert.are.equal("healing_potion", health(H, 430))
        assert.are.equal("healthstone", health(H, 210))
        health(H, SECRET)
        H.Hekili:FireToggle("defensives", "off")
        fixture.read(H, 0.2)
        assert.is_nil(cue(H, "healing_potion"))
        assert.is_nil(cue(H, "healthstone"))
    end)

    it("uses Reckless Swings above 30 percent on ordinary enemies, even with Gore Drinker already active", function()
        local H = fight(15, { health = SECRET, talents = { [RECKLESS] = 1, [GORE] = 2 } })
        drinker(H, true)
        assert.are_not.equal("reckless_swings", fixture.read(H))
        local high = assert(cue(H, "reckless_swings"))
        assert.are.equal(100, high.percent)
        assert.is_true(high.playerFloor > 30 and high.playerFloor <= 30.1)
        assert.are_not.equal("reckless_swings", health(H, 299))
        assert.are_not.equal("reckless_swings", health(H, 300))
        assert.are.equal("reckless_swings", health(H, 301))
        assert.are.equal("reckless_swings", health(H, 1000))
    end)

    it("requires the talent, active swings and a reachable target and respects the player's ability disable", function()
        for _, options in ipairs({
            { talents = {} },
            { autoAttack = false },
            { distance = 12 },
            { noWeapon = true },
            { instance = "party", group = 5, idleTarget = true },
        }) do
            options.health, options.talents = SECRET, options.talents or { [RECKLESS] = 1 }
            local H = fight(5, options)
            assert.are_not.equal("reckless_swings", fixture.read(H))
            assert.is_nil(cue(H, "reckless_swings"))
        end
        local H = fight(10, { health = SECRET, talents = { [RECKLESS] = 1 } })
        H.Hekili.Engine.settings.specs[H.Hekili.State.spec.id].abilities.reckless_swings.disabled = true
        fixture.read(H)
        assert.is_nil(cue(H, "reckless_swings"))
    end)

    it("gives a payable interrupt priority over the health-spending attack during a cast", function()
        local H = fight(15, { form = 1, health = SECRET, talents = { [RECKLESS] = 1 } })
        fixture.cast(H, true)
        assert.are.equal("shield_bash", fixture.read(H))
        assert.is_nil(cue(H, "reckless_swings"))
    end)

    it("saves Bloodrage during Gore Drinker and first offers its health cost at 65 percent", function()
        -- Berserker Rage would trigger Gore Drinker for free in Berserker Stance.
        local H = fight(0, { form = 1, bloodrageReady = true, health = SECRET, talents = { [GORE] = 2 } })
        assert.are_not.equal("bloodrage", fixture.read(H))
        local high = assert(cue(H, "bloodrage"))
        assert.are.equal(65, high.playerFloor)
        assert.are.equal(100, high.percent)
        assert.are_not.equal("bloodrage", health(H, 649))
        assert.are.equal("bloodrage", health(H, 650))
        assert.are.equal("bloodrage", health(H, 1000))
        drinker(H, true)
        local first = fixture.read(H)
        local rec = H.Hekili.Engine.Output.Primary.recs[1]
        local state = H.Hekili.State
        state.reset("Primary")
        assert.is_true(state.buff.gore_drinker.up)
        if first == "bloodrage" then
            assert.is_true(
                rec.time + 0.01 >= state.buff.gore_drinker.remains,
                ("Bloodrage at %.3f with %.3f seconds of Gore Drinker left"):format(
                    rec.time,
                    state.buff.gore_drinker.remains
                )
            )
        end
        health(H, SECRET)
        assert.is_nil(cue(H, "bloodrage"))
        drinker(H, false)
        assert.are.equal("bloodrage", health(H, 650))
        assert.are.equal(0, H.Hekili.Engine.Output.Primary.recs[1].time)
    end)

    it("can use Berserker Rage while low on rage, after existing Gore Drinker healing ends", function()
        local H = fight(0, { talents = { [GORE] = 2, [20500] = 2 } })
        drinker(H, true)
        assert.are_not.equal("berserker_rage", fixture.read(H))
        drinker(H, false)
        assert.are.equal("berserker_rage", fixture.read(H))
    end)

    it("offers Piercing Howl while retreating from a solo pursuer at 25 percent, with an available slow", function()
        local options = { health = SECRET, talents = { [HOWL] = 1 } }
        local H = retreat(20, options)
        assert.are_not.equal("piercing_howl", fixture.read(H))
        assert.are.equal(25, cue(H, "piercing_howl").percent)
        assert.are_not.equal("piercing_howl", health(H, 251))
        assert.are.equal("piercing_howl", health(H, 250))
        H.ctl.itemCount[118] = 1
        H.ctl.items[118] = { "Minor Healing Potion", icon = 134829 }
        H.Fire("BAG_UPDATE_DELAYED")
        assert.are.equal("healing_potion", fixture.read(H))
        H.ctl.itemCount[118] = 0
        H.Fire("BAG_UPDATE_DELAYED")
        H.ctl.unitIs.targettarget = "party1"
        H.Fire("UNIT_TARGET", "target")
        assert.are_not.equal("piercing_howl", fixture.read(H))
        H.ctl.unitIs.targettarget = "player"
        H.Fire("UNIT_TARGET", "target")
        H.ctl.groupMembers = 2
        H.Fire("GROUP_ROSTER_UPDATE")
        assert.are_not.equal("piercing_howl", fixture.read(H))
        H.ctl.groupMembers = 0
        H.Fire("GROUP_ROSTER_UPDATE")
        fixture.cast(H, true)
        assert.are_not.equal("piercing_howl", fixture.read(H))
        H.Fire("UNIT_SPELLCAST_STOP", "target", nil, nil, 77)
        options.moving = false
        H.Fire("PLAYER_STOPPED_MOVING")
        assert.are_not.equal("piercing_howl", fixture.read(H))
        options.moving = true
        H.Fire("PLAYER_STARTED_MOVING")
        H.ctl.current[6603] = true
        assert.are_not.equal("piercing_howl", fixture.read(H))
        H.ctl.current[6603] = false
        H.Hekili:FireToggle("defensives", "off")
        assert.are_not.equal("piercing_howl", fixture.read(H))
        assert.is_nil(cue(H, "piercing_howl"))
    end)

    it("saves Intimidating Shout for an isolated retreat at 15 percent after consumables and Howl", function()
        local H = retreat(25, { health = SECRET, creature = "humanoid" })
        assert.are_not.equal("intimidating_shout", fixture.read(H))
        assert.are.equal(15, cue(H, "intimidating_shout").percent)
        assert.are_not.equal("intimidating_shout", health(H, 1000))
        assert.are_not.equal("intimidating_shout", health(H, 151))
        assert.are.equal("intimidating_shout", health(H, 150))
        H.ctl.itemCount[118] = 1
        H.ctl.items[118] = { "Minor Healing Potion", icon = 134829 }
        H.Fire("BAG_UPDATE_DELAYED")
        assert.are.equal("healing_potion", fixture.read(H))
        H.ctl.itemCount[118] = 0
        H.Fire("BAG_UPDATE_DELAYED")
        H.Hekili:FireToggle("defensives", "off")
        assert.are_not.equal("intimidating_shout", fixture.read(H))
        H = retreat(25, { health = 150, creature = "beast", talents = { [HOWL] = 1 } })
        assert.are.equal("piercing_howl", fixture.read(H))
    end)

    it(
        "withholds the fear with another possible victim, a bleeding or unsuitable target, a party or insufficient Rage",
        function()
            local H = retreat(25, { health = 140, creature = "beast" })
            assert.are.equal("intimidating_shout", fixture.read(H))
            local ctl = H.ctl
            ctl.exists.nameplate1, ctl.unitCombat.nameplate1 = true, false
            ctl.guid.nameplate1 = "Creature-0-0-0-0-347-000003"
            ctl.distance.nameplate1 = 7
            H.Fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
            assert.are_not.equal("intimidating_shout", fixture.read(H))
            ctl.distance.nameplate1 = nil
            assert.are_not.equal("intimidating_shout", fixture.read(H))
            ctl.exists.nameplate1 = false
            H.Fire("NAME_PLATE_UNIT_REMOVED", "nameplate1")
            for _, bleed in ipairs({ 772, 23255 }) do
                ctl.auras.target.HARMFUL[1] = {
                    spellId = bleed,
                    expirationTime = ctl.now + 20,
                    duration = 20,
                    applications = 1,
                    sourceUnit = "player",
                }
                H.Fire("UNIT_AURA", "target")
                assert.are_not.equal("intimidating_shout", fixture.read(H), "bleed " .. bleed)
            end
            ctl.auras.target.HARMFUL[1] = nil
            H.Fire("UNIT_AURA", "target")
            ctl.groupMembers = 2
            H.Fire("GROUP_ROSTER_UPDATE")
            assert.are_not.equal("intimidating_shout", fixture.read(H))
            H = retreat(24, { health = SECRET, creature = "humanoid" })
            fixture.read(H)
            assert.is_nil(cue(H, "intimidating_shout"))
            H = retreat(25, { health = SECRET, creature = "undead" })
            fixture.read(H)
            assert.is_nil(cue(H, "intimidating_shout"))
        end
    )
end)
