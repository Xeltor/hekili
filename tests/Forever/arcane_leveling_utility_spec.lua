local f = require("Forever.helpers.arcane_leveling")
local SECRET = require("Game.State.helpers.fake_api").SECRET
local WAND = { 11287, "Lesser Magic Wand", "INVTYPE_RANGEDRIGHT", 2, 19 }

local function wandMage(options, known)
    options.weapon = options.weapon or WAND
    options.beforeLoad = function(h)
        h.ctl.ranged = { options.speed or 1.2, options.low or 20, options.high or 26, 0, 0, 1 }
        h.ctl.regen[0] = { 0, 0 }
    end
    return f.mage(25, known or { 116, 5019 }, options)
end

local function dungeonPack()
    local H = f.mage(30, { 116, 837, 2120, 10 }, { instance = "party", group = 5, targetVictim = "party1" })
    local c = H.ctl
    c.roles.party1 = "TANK"
    c.exists.party1 = true
    c.exists.nameplate1, c.distance.nameplate1, c.unitCombat.nameplate1 = true, 18, true
    c.exists.nameplate1target, c.unitIs.nameplate1target = true, "party1"
    c.guid.nameplate1 = "Creature-0-0-0-0-99-2"
    H.Fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
    return H
end

describe("Arcane leveling group control and recovery", function()
    it("maintains one Flamestrike area and channels Blizzard only on a real Clearcasting proc", function()
        local H = dungeonPack()
        assert.are.equal("flamestrike", f.pick(H))
        H.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-flamestrike", 2120)
        assert.are_not.equal("flamestrike", f.pick(H, 1.6))
        assert.are_not.equal("blizzard", f.pick(H))
        H.ctl.auras.player.HELPFUL[1] =
            { spellId = 12536, expirationTime = H.ctl.now + 10, duration = 15, applications = 1 }
        H.Fire("UNIT_AURA", "player")
        assert.are.equal("blizzard", f.pick(H))
        H.ctl.auras.player.HELPFUL[1] = nil
        H.Fire("UNIT_AURA", "player")
        assert.are.equal("flamestrike", f.pick(H, 8.1))
    end)

    it("holds ground AoE for single target, unconfirmed range, loose or crowd-control targets", function()
        local H = dungeonPack()
        local function held()
            local key = f.pick(H)
            assert.are_not.equal("flamestrike", key)
            assert.are_not.equal("blizzard", key)
        end
        H.Hekili:FireToggle("mode", "single")
        held()
        H.Hekili:FireToggle("mode", "automatic")
        H.ctl.distance.nameplate1 = SECRET
        held()
        H.ctl.distance.nameplate1, H.ctl.unitIs.nameplate1target = 18, "player"
        held()
        H.ctl.unitIs.nameplate1target, H.ctl.unitCombat.nameplate1 = "party1", false
        held()
        H.ctl.unitCombat.nameplate1, H.ctl.unitIs.nameplate1 = true, "target"
        held()
        H.ctl.unitIs.nameplate1, H.ctl.raidMarks.nameplate1 = nil, 5
        held()
        H.ctl.raidMarks.nameplate1 = nil
        H.ctl.auras.nameplate1 = { HARMFUL = { { spellId = 1320379, sourceUnit = "party2" } } }
        H.Fire("UNIT_AURA", "nameplate1")
        held()
        H.ctl.auras.nameplate1.HARMFUL = {}
        H.ctl.exists.nameplate2, H.ctl.distance.nameplate2 = true, 8
        H.ctl.guid.nameplate2, H.ctl.unitCombat.nameplate2 = "Creature-0-0-0-0-98-3", true
        H.ctl.exists.nameplate2target, H.ctl.unitIs.nameplate2target = true, "player"
        H.Fire("NAME_PLATE_UNIT_ADDED", "nameplate2")
        held()
    end)

    it("peels a nearby attacker and leaves distant enemies and the tank's target alone", function()
        local o = { range = 5 }
        local H = f.mage(25, { 116, 122, 865 }, o)
        H.Hekili.DB.profile.toggles.defensives.separate = false
        H.Hekili:FireToggle("defensives", "on")
        local action, rec = f.pick(H)
        assert.are.equal("frost_nova_rank_1", action)
        assert.are.equal(122, rec.actionID)
        H.ctl.exists.nameplate1, H.ctl.distance.nameplate1 = true, 5
        H.ctl.auras.nameplate1 = { HARMFUL = { { spellId = 1320379, sourceUnit = "party2" } } }
        H.Fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
        assert.are_not.equal("frost_nova_rank_1", f.pick(H))
        H.ctl.exists.nameplate1 = false
        H.ctl.distance.target = 12
        assert.are_not.equal("frost_nova_rank_1", f.pick(H))
        H.ctl.distance.target, H.ctl.unitIs.targettarget = 5, "party1"
        assert.are_not.equal("frost_nova_rank_1", f.pick(H))
    end)

    it("waits for the close-range bracket before recommending Frost Nova", function()
        local H = f.mage(25, { 116, 122 }, { range = 9 })
        H.Hekili.DB.profile.toggles.defensives.separate = false
        H.Hekili:FireToggle("defensives", "on")

        assert.are.equal("frostbolt", f.pick(H))
        H.ctl.distance.target = 5
        assert.are.equal("frost_nova_rank_1", f.pick(H))
        H.ctl.distance.target = 6
        assert.are.equal("frostbolt", f.pick(H))
        H.ctl.distance.target = 5
        assert.are.equal("frost_nova_rank_1", f.pick(H))
        H.ctl.distance.target = SECRET
        assert.are_not.equal("frost_nova_rank_1", f.pick(H))
    end)

    it("reserves a moon-marked eligible mob for rank-one Polymorph and protects an observed sheep", function()
        local H = f.mage(24, { 116, 118, 12824 }, { instance = "party", group = 3, targetVictim = "party1" })
        local c = H.ctl
        c.creature.target, c.raidMarks.target = "humanoid", 5
        c.ranges[118], c.ranges[12824] = { 0, 30 }, { 0, 30 }
        H.Fire("PLAYER_TARGET_CHANGED")
        local key, rec = f.pick(H)
        assert.are.equal("polymorph_rank_1", key)
        assert.are.equal(118, rec.actionID)
        c.raidMarks.target = nil
        c.auras.target.HARMFUL[1] = { spellId = 1320379, expirationTime = c.now + 20, applications = 1 }
        H.Fire("UNIT_AURA", "target")
        assert.is_nil(f.pick(H))
        c.auras.target.HARMFUL[1] = nil
        H.Fire("UNIT_AURA", "target")
        assert.are_not.equal("polymorph_rank_1", f.pick(H))
        c.raidMarks.target, c.creature.target = 5, "mechanical"
        H.Fire("PLAYER_TARGET_CHANGED")
        assert.are_not.equal("polymorph_rank_1", f.pick(H))
        local enemyPlayer = f.mage(35, { 118, 1326079 }, { instance = "pvp", playerTarget = true })
        enemyPlayer.ctl.creature.target, enemyPlayer.ctl.raidMarks.target = "humanoid", 5
        enemyPlayer.Fire("PLAYER_TARGET_CHANGED")
        assert.are.equal("arcane_wrath", f.pick(enemyPlayer))
    end)

    it("recovers mana between pulls and uses a nearby eligible body before Evocation", function()
        local H = f.mage(30, { 116, 12051, 20577 }, {
            prepull = true,
            dead = true,
            range = 3,
            mana = 300,
            race = "Scourge",
            beforeLoad = function(h)
                h.env.IsMounted = function()
                    return h.ctl.mounted == true
                end
            end,
        })
        H.Hekili.DB.profile.toggles.defensives.separate = false
        H.Hekili:FireToggle("defensives", "on")
        H.Hekili:FireToggle("cooldowns", "on")
        H.ctl.creature.target, H.ctl.usable[20577] = "humanoid", { true, false }
        H.Fire("PLAYER_TARGET_CHANGED")
        assert.are.equal("cannibalize", f.pick(H))
        H.ctl.distance.target = 12
        assert.are.equal("evocation", f.pick(H))
        H.ctl.auras.player.HELPFUL[1] = { spellId = 430, expirationTime = H.ctl.now + 10, applications = 1 }
        H.Fire("UNIT_AURA", "player")
        assert.is_nil(f.pick(H))
        H.ctl.auras.player.HELPFUL = {}
        H.Fire("UNIT_AURA", "player")
        H.ctl.mounted = true
        assert.is_nil(f.pick(H))
        H.ctl.mounted, H.ctl.dead.target = false, false
        H.Fire("PLAYER_TARGET_CHANGED")
        assert.are_not.equal("evocation", f.pick(H))
        assert.are_not.equal("cannibalize", f.pick(H))
    end)

    it("finishes in one or two timely shots using the equipped wand's damage and speed", function()
        assert.are.equal("shoot", f.pick(wandMage({ range = 10, targetHealth = 15 })))
        assert.are.equal("shoot", f.pick(wandMage({ range = 10, targetHealth = 36 })))
        assert.are.equal("frostbolt", f.pick(wandMage({ range = 25, targetHealth = 36 })))
        assert.are.equal("frostbolt", f.pick(wandMage({ range = 10, targetHealth = 36, speed = 2.5 })))
        assert.are.equal("frostbolt", f.pick(wandMage({ range = 10, targetHealth = 36, low = 8, high = 12 })))
        assert.are.equal("frostbolt", f.pick(wandMage({ range = 10, targetHealth = 100, kind = "elite" })))
    end)

    it("lets the wand repeat on a finishing target and restarts it when stopped", function()
        local H = wandMage({ range = 12, targetHealth = 15 })
        assert.are.equal("shoot", f.pick(H))
        H.Fire("START_AUTOREPEAT_SPELL")
        assert.is_nil(f.pick(H))
        H.Fire("STOP_AUTOREPEAT_SPELL")
        assert.are.equal("shoot", f.pick(H))
    end)

    it("resumes casting on a new enemy whose nameplate shows it fighting the party", function()
        local H = wandMage({ range = 12, targetHealth = 15, instance = "party", group = 5 })
        assert.are.equal("shoot", f.pick(H))
        H.Fire("START_AUTOREPEAT_SPELL")
        assert.is_nil(f.pick(H))
        local c = H.ctl
        c.unitHealth.target, c.guid.target, c.unitCombat.target = 1000, SECRET, SECRET
        c.unitIs.targettarget, c.inParty.targettarget, c.threat.target = nil, nil, nil
        c.unitIs.target, c.exists.nameplate1 = "nameplate1", true
        c.unitCombat.nameplate1, c.inParty.nameplate1target = true, true
        H.Fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
        H.Fire("PLAYER_TARGET_CHANGED")
        assert.is_true(H.ns.Facade.TargetInPlayerCombat())
        assert.are.equal("frostbolt", f.pick(H))
        c.unitCombat.target, c.unitCombat.nameplate1 = false, false
        H.Fire("PLAYER_TARGET_CHANGED")
        assert.is_nil(f.pick(H))
    end)

    it("uses a small health bound only for ordinary mobs with unknown remaining time", function()
        local H = wandMage({ range = 10 })
        H.ctl.unitHealth.target = SECRET
        H.ns.Facade.TargetHealthUpperFraction = function()
            return 0.03, false
        end
        H.Fire("UNIT_HEALTH", "target")
        assert.are.equal("shoot", f.pick(H))
        H.Hekili.GetTTD = function()
            return 30
        end
        assert.are.equal("frostbolt", f.pick(H))
        H.Hekili.GetTTD = function()
            return 3600
        end
        H.ctl.classification = "elite"
        H.Fire("PLAYER_TARGET_CHANGED")
        assert.are.equal("frostbolt", f.pick(H))
    end)

    it("keeps a one-shot finish and spends a proc that can beat a two-shot finish", function()
        local known = { 116, 5019, 5143 }
        local proc = { [400589] = 1 }
        local single = wandMage({ range = 25, speed = 2.4, targetHealth = 15, buffs = proc }, known)
        assert.are.equal("shoot", f.pick(single))
        local pair = wandMage({ range = 10, targetHealth = 36, buffs = proc }, known)
        assert.are.equal("arcane_missiles", f.pick(pair))
    end)

    it("uses Fire Blast when the target will die before the next wand shot can land", function()
        local H = wandMage({ targetHealth = 15, range = 15, speed = 2.4 }, { 116, 5019, 2136 })
        H.Hekili.GetTTD = function()
            return 1
        end
        assert.are.equal("fire_blast", f.pick(H))
        H.Fire("START_AUTOREPEAT_SPELL")
        assert.are.equal("fire_blast", f.pick(H))
    end)

    it("spends an observed free Missiles proc over an active wand on a surviving enemy", function()
        for _, proc in ipairs({ 400589, 12536 }) do
            local H = wandMage({ targetHealth = 100, mana = 0, range = 12 }, { 116, 5019, 5143 })
            assert.are.equal("shoot", f.pick(H))
            H.Fire("START_AUTOREPEAT_SPELL")
            assert.is_nil(f.pick(H))
            H.ctl.auras.player.HELPFUL[1] = {
                spellId = proc,
                expirationTime = H.ctl.now + 10,
                duration = 15,
                applications = 1,
                sourceUnit = "player",
            }
            H.Fire("UNIT_AURA", "player")
            assert.are.equal("arcane_missiles", f.pick(H))
        end
    end)

    it("wands a healthy enemy when out of mana and casts an affordable trained filler otherwise", function()
        assert.are.equal("shoot", f.pick(wandMage({ mana = 0, range = 25 })))
        assert.are.equal("frostbolt", f.pick(wandMage({ mana = 35, range = 25 })))
        assert.are_not.equal("shoot", f.pick(wandMage({ prepull = true, mana = 0, range = 12 })))
    end)

    it("requires a stationary Mage, a known usable Shoot, an equipped wand and confirmed range", function()
        local H = wandMage({ targetHealth = 15, range = 25 })
        assert.are.equal("shoot", f.pick(H))
        H.ctl.usable[5019] = { false, false }
        assert.are_not.equal("shoot", f.pick(H))
        H.ctl.usable[5019], H.ctl.distance.target = { true, false }, SECRET
        assert.are_not.equal("shoot", f.pick(H))
        H.ctl.distance.target = 35
        assert.are_not.equal("shoot", f.pick(H))
        assert.are_not.equal("shoot", f.pick(wandMage({ targetHealth = 15, range = 15, moving = true })))
        assert.are_not.equal("shoot", f.pick(f.mage(25, { 116, 5019 }, { targetHealth = 15 })))
        local bow = { 2504, "Worn Shortbow", "INVTYPE_RANGED", 2, 2 }
        assert.are_not.equal("shoot", f.pick(wandMage({ targetHealth = 15, weapon = bow })))
        assert.are_not.equal("shoot", f.pick(wandMage({ targetHealth = 15 }, { 116 })))
    end)
end)
