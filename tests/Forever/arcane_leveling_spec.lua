local fixture = require("Forever.helpers.arcane_leveling")
local SECRET = require("Game.State.helpers.fake_api").SECRET
local mage, pick = fixture.mage, fixture.pick

local BARRAGE, CLEARCASTING, CHARGES = 400589, 12536, 400573
local barrageTalent = { [400588] = 2 }
local apprentice = { 133, 116, 205, 837, 5143 }
local blastMage = { 116, 205, 837, 7322, 5143, 5144, 400574 }
local wrathMage = { 116, 205, 837, 7322, 5143, 5144, 400574, 1326079 }

describe("MrRonit's Arcane leveling rotation", function()
    it("recovers an already firing wand on world entry even between shots", function()
        local active = true
        local H = mage(15, { 5019 }, {
            weapon = { 11287, "Lesser Magic Wand", "INVTYPE_RANGEDRIGHT", 2, 19 },
            targetHealth = 15,
            beforeLoad = function(h)
                h.env.C_ActionBar.FindSpellActionButtons = function(spell)
                    if spell == 5019 then
                        return { 7, 12 }
                    end
                end
                h.env.C_ActionBar.IsAutoRepeatAction = function(slot)
                    if slot == 7 then
                        return SECRET
                    end
                    return slot == 12 and active
                end
            end,
        })
        assert.is_nil(pick(H))
        active = false
        H.Fire("STOP_AUTOREPEAT_SPELL")
        assert.are.equal("shoot", pick(H))
    end)

    it("uses only readable absolute health when sizing a wand shot", function()
        local H = mage(15, { 116 }, { targetHealth = 41 })
        assert.are.equal(41, H.ns.Facade.TargetHealthCurrent())
        H.ctl.unitHealth.target = SECRET
        assert.is_nil(H.ns.Facade.TargetHealthCurrent())
    end)

    it("can start at level one, and uses a trained damage rank before proc talents", function()
        assert.are.equal("fireball", pick(mage(1, { 133 }, { prepull = true })))
        assert.are.equal("frostbolt", pick(mage(14, apprentice, { prepull = true })))
        assert.are_not.equal("frostbolt_rank_1", pick(mage(14, apprentice)))
        local H = mage(1, { 133 })
        assert.are.equal("fireball", pick(mage(6, { 133, 143, 116 })))
        assert.are.equal("frostbolt", pick(mage(8, { 133, 143, 116, 205 })))
        assert.is_true(H.Hekili:GetSpecialization(100081).supportsLeveling)
        assert.is_falsy(H.Hekili:GetSpecialization(100082).supportsLeveling)
    end)

    it("opens with the full Frostbolt, then fishes with Rank 1 only with a usable proc payoff", function()
        local H = mage(15, apprentice, { prepull = true, talents = barrageTalent })
        assert.are.equal("frostbolt", pick(H))
        local k, r = pick(mage(15, apprentice, { talents = barrageTalent }))
        assert.are.equal("frostbolt_rank_1", k)
        assert.are.equal(116, r.actionID)
        assert.are_not.equal("frostbolt_rank_1", pick(mage(15, { 116, 205, 837 }, { talents = barrageTalent })))
    end)

    it("uses a free Missiles channel before the first or second Blast and after the stack cap", function()
        for _, proc in ipairs({ BARRAGE, CLEARCASTING }) do
            for _, charges in ipairs({ 0, 1, 2 }) do
                local buffs = { [proc] = 1 }
                if charges > 0 then
                    buffs[CHARGES] = charges
                end
                assert.are.equal(
                    "arcane_missiles",
                    pick(mage(22, blastMage, { buffs = buffs, talents = barrageTalent }))
                )
            end
        end
    end)

    it("spends an in-combat Barrage read from Tracked Buffs when the aura is protected", function()
        local cooldownID = 199273
        local item
        local H = mage(15, apprentice, {
            talents = { [400588] = 1 },
            beforeLoad = function(h)
                local ctl = h.ctl
                ctl.viewer.sets[2] = { cooldownID }
                ctl.viewer.infos[cooldownID] = { spellID = 400588, linkedSpellIDs = { BARRAGE } }
                item = ctl.ViewerItem("BuffIconCooldownViewer", 1, cooldownID)
            end,
        })
        H.ctl.auras.player.HELPFUL[1] = SECRET
        H.Fire("UNIT_AURA", "player")
        assert.are.equal("frostbolt_rank_1", pick(H))

        H.ctl.ViewerAura(item, "player", BARRAGE)
        local key, rec = pick(H)
        assert.are.equal("arcane_missiles", key)
        assert.are.equal(0, rec.cost)
    end)

    it("spends a carried Missile Barrage proc on the next outdoor pull", function()
        for _, setup in ipairs({ { 15, apprentice }, { 27, wrathMage } }) do
            local H = mage(setup[1], setup[2], { prepull = true, buffs = { [BARRAGE] = 1 } })
            assert.are.equal("arcane_missiles", pick(H))
        end
    end)

    it("keeps the normal opener with only Clearcasting or without trained Missiles", function()
        assert.are.equal("arcane_wrath", pick(mage(27, wrathMage, { prepull = true, buffs = { [CLEARCASTING] = 1 } })))
        assert.are.equal("frostbolt", pick(mage(15, { 116, 205, 837 }, { prepull = true, buffs = { [BARRAGE] = 1 } })))
        assert.is_nil(pick(mage(27, wrathMage, { prepull = true, moving = true, buffs = { [BARRAGE] = 1 } })))
        assert.is_nil(pick(mage(27, wrathMage, { prepull = true, range = 40, buffs = { [BARRAGE] = 1 } })))
        assert.is_nil(pick(mage(27, wrathMage, { prepull = true, instance = "party", buffs = { [BARRAGE] = 1 } })))
    end)

    it("builds to two paid Blasts, uses the cheap filler and resumes Blast when stacks expire", function()
        assert.are.equal("arcane_blast", pick(mage(20, blastMage, { talents = barrageTalent })))
        assert.are.equal(
            "arcane_blast",
            pick(mage(20, blastMage, { talents = barrageTalent, buffs = { [CHARGES] = 1 } }))
        )
        local H = mage(20, blastMage, { talents = barrageTalent, buffs = { [CHARGES] = 2 } })
        assert.are.equal("frostbolt_rank_1", pick(H))
        H.ctl.auras.player.HELPFUL = {}
        H.Fire("UNIT_AURA", "player")
        assert.are.equal("arcane_blast", pick(H, 16))
    end)

    it("switches the opener when Wrath is trained and does not initiate idle dungeon pulls", function()
        for _, level in ipairs({ 27, 45, 60 }) do
            assert.are.equal("arcane_wrath", pick(mage(level, wrathMage, { prepull = true })))
            assert.are.equal("frostbolt", pick(mage(level, blastMage, { prepull = true })))
        end
        assert.is_nil(pick(mage(35, wrathMage, { instance = "party", group = 5, prepull = true })))
        assert.is_nil(pick(mage(60, wrathMage, { instance = "party", group = 5, boss = true, prepull = true })))
        assert.are.equal(
            "arcane_blast",
            pick(mage(35, wrathMage, { instance = "party", group = 5, targetVictim = "party1" }))
        )
    end)

    it("shows Arcane Blast while the opening Frostbolt is flying outdoors or in a dungeon", function()
        for _, instance in ipairs({ "none", "party" }) do
            local H = mage(20, blastMage, {
                instance = instance,
                group = instance == "party" and 5 or 0,
                prepull = true,
            })
            assert.are.equal(instance == "none" and "frostbolt" or nil, pick(H))
            H.ctl.names.target = "Forest Spider"
            H.Fire("UNIT_SPELLCAST_SENT", "player", "Forest Spider", "Cast-pull", 7322)
            H.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-pull", 7322)
            assert.are.equal("arcane_blast", pick(H), instance)
        end
    end)

    it("keeps the regular Arcane priority against engaged players and battleground NPCs", function()
        for _, instance in ipairs({ "none", "pvp", "arena" }) do
            assert.are.equal("arcane_wrath", pick(mage(32, wrathMage, { instance = instance, playerTarget = true })))
            assert.is_nil(pick(mage(32, wrathMage, { instance = instance, playerTarget = true, idleTarget = true })))
        end
        assert.are.equal("arcane_wrath", pick(mage(32, wrathMage, { instance = "pvp" })))
        assert.is_nil(pick(mage(32, wrathMage, { instance = "pvp", range = 45 })))
    end)

    it("finishes with an instant Fire Blast when no wand is equipped and the target is in range", function()
        local known = { 116, 2136, 400574 }
        assert.are.equal("fire_blast", pick(mage(20, known, { targetHealth = 24 })))
        assert.are.equal("arcane_blast", pick(mage(20, known, { targetHealth = 100 })))
        assert.are.equal("arcane_blast", pick(mage(20, known, { targetHealth = 24, range = 25 })))
    end)

    it("follows Wrath with the cheap slow only for a pursuing enemy without an existing slow", function()
        local function afterWrath(o, chilled)
            local H = mage(30, wrathMage, o)
            if chilled then
                H.ctl.auras.target.HARMFUL[1] = { spellId = 837, expirationTime = H.ctl.now + 6, applications = 1 }
                H.Fire("UNIT_AURA", "target")
            end
            H.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-wrath", 1326079)
            return pick(H, 1.6)
        end
        assert.are.equal("frostbolt_rank_1", afterWrath({ targetSpeed = 7 }))
        assert.are.equal("arcane_blast", afterWrath({ targetSpeed = 0 }))
        assert.are.equal("arcane_blast", afterWrath({ targetSpeed = 7, targetVictim = "party1" }))
        assert.are.equal("arcane_blast", afterWrath({ targetSpeed = 7 }, true))
    end)

    it("pairs Presence of Mind with ready Wrath on a durable enemy and spends a Barrage first", function()
        local known = { 116, 5143, 400574, 1326079, 12043 }
        local function damage(o)
            local H = mage(40, known, o)
            H.Hekili.DB.profile.toggles.cooldowns.separate = false
            H.Hekili:FireToggle("cooldowns", "on")
            return pick(H)
        end
        assert.are.equal("presence_of_mind", damage({ kind = "elite" }))
        assert.are.equal("arcane_wrath", damage({ kind = "elite", buffs = { [12043] = 1 }, moving = true }))
        assert.are.equal("arcane_missiles", damage({ kind = "elite", buffs = { [BARRAGE] = 1 } }))
        assert.are.equal("arcane_blast", damage({ kind = "normal" }))
    end)

    it("holds offense on friendly, dead, distant or unconfirmed targets", function()
        for _, conditions in ipairs({
            { friendly = true },
            { dead = true },
            { noTarget = true },
            { range = 45 },
            { range = SECRET },
        }) do
            conditions.prepull = true
            assert.is_nil(pick(mage(27, wrathMage, conditions)))
        end
    end)
end)
