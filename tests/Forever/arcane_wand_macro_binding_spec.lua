local leveling = require("Forever.helpers.arcane_leveling")
local SECRET = require("Game.State.helpers.fake_api").SECRET

local SLOT, KEY = 61, "ALT-1"
local function macroMage(known, spellName, rankName)
    spellName, rankName = spellName or "Frostbolt", rankName or "Rank"
    local meta = {
        body = "/stopattack\n/cast " .. spellName,
        kind = "macro",
        label = "Wand follow-up",
        accountName = "Wand follow-up",
        characterName = "Other button",
        command = "MULTIACTIONBAR1BUTTON1",
        slotID = 7,
        feedback = 116,
        ranks = { [116] = rankName .. " 1", [205] = rankName .. " 2", [837] = rankName .. " 3" },
    }
    local H = leveling.mage(14, known, {
        beforeLoad = function(world)
            local env, ctl = world.env, world.ctl
            local original = env.C_Spell.GetSpellInfo
            env.C_Spell.GetSpellInfo = function(id)
                if type(id) == "string" then
                    if id == spellName then
                        if meta.missingSpell then
                            return nil
                        end
                        if meta.unreadableSpell then
                            return { spellID = SECRET, name = spellName }
                        end
                        id = ctl.known[837] and 837 or ctl.known[205] and 205 or 116
                    elseif id == "Fireball" then
                        id = 133
                    elseif id == "Fire Blast" then
                        id = 2136
                    elseif id == "Holy Light" then
                        id = 635
                    else
                        return nil
                    end
                end
                local info = original(id)
                if id == 116 or id == 205 or id == 837 then
                    info.name = spellName
                end
                if id == 133 then
                    info.name = "Fireball"
                end
                if id == 2136 then
                    info.name = "Fire Blast"
                end
                if id == 635 then
                    info.name = "Holy Light"
                end
                return info
            end
            env.C_Spell.GetSpellSubtext = function(id)
                return meta.ranks[id]
            end
            env.Constants = env.Constants or {}
            env.Constants.MacroConsts = { MAX_ACCOUNT_MACROS = 120 }
            env.GetNumMacros = function()
                return 1, 1
            end
            env.C_Macro.GetMacroName = function(i)
                if i == 1 then
                    return meta.accountName
                end
                if i == 121 then
                    return meta.characterName
                end
            end
            env.C_ActionBar.GetActionText = function(slot)
                if slot == SLOT then
                    return meta.label
                end
            end
            env.GetMacroBody = function(i)
                if i == 1 then
                    return meta.body
                end
            end
            env.GetMacroSpell = function()
                return meta.feedback
            end
            env.GetBindingAction = function(key)
                if key == KEY then
                    return meta.command
                end
            end
            env.GetBindingKey = function(command)
                if command == meta.command then
                    return KEY
                end
            end
            env.GetActionInfo = function(slot)
                if slot == SLOT then
                    return meta.kind, meta.slotID
                end
            end
        end,
    })
    return H, meta
end

describe("Arcane spell bindings that stop wand auto-repeat", function()
    it("uses the highest learned Frostbolt as ranks are trained without verifying an exact-rank button", function()
        local H, meta = macroMage({ 116 })
        local function highest(id)
            local spell, highestOnly = H.Hekili:WandStopCastMacroSpell(SLOT)
            assert.are.equal(id, spell)
            assert.is_true(highestOnly)
            assert.is_true(H.Hekili:BindingCastsRecommendedRank("frostbolt", KEY))
            assert.is_false(H.Hekili:BindingCastsRecommendedRank("frostbolt_rank_1", KEY))
        end
        highest(116)
        H.ctl.known[205] = true
        H.Fire("SPELLS_CHANGED")
        highest(205)
        meta.body, meta.feedback = "#showtooltip Fireball\r\n/stopattack\r\n/cast Frostbolt", 133
        highest(205)
        meta.command = "OPENALLBAGS"
        assert.is_false(H.Hekili:BindingCastsRecommendedRank("frostbolt", KEY))
    end)

    it("checks a literal spellbook rank, including the localized spell name and rank label", function()
        for _, row in ipairs({ { "Frostbolt", "Rank" }, { "Éclair de givre", "Rang" } }) do
            local name, rank = row[1], row[2]
            local H, meta = macroMage({ 116, 205 }, name, rank)
            meta.body = "#showtooltip\n/stopattack\n/cast " .. name .. "(" .. rank .. " 1)"
            meta.slotID, meta.feedback = 205, 205 -- Forever may return a spell ID for a macro slot.
            local spell, highestOnly = H.Hekili:WandStopCastMacroSpell(SLOT)
            assert.are.equal(116, spell)
            assert.is_falsy(highestOnly)
            assert.is_true(H.Hekili:BindingCastsRecommendedRank("frostbolt_rank_1", KEY))
            assert.is_false(H.Hekili:BindingCastsRecommendedRank("frostbolt", KEY))
            meta.body = "/stopattack\n/cast " .. name .. "(" .. rank .. " 3)"
            assert.is_nil((H.Hekili:WandStopCastMacroSpell(SLOT)), "rank three is untrained")
            assert.is_false(H.Hekili:BindingCastsRecommendedRank("frostbolt_rank_1", KEY))
        end
    end)

    it("requires a literal stop and cast and refuses extra commands, alternatives and unsupported spells", function()
        local H, meta = macroMage({ 116, 205, 133, 635 })
        meta.feedback, meta.slotID = 205, 205
        for _, body in ipairs({
            "/stopattack\n/cast Holy Light",
            "/stopattack\n/cast Unknown spell",
            "/stopattack [combat]\n/cast Frostbolt",
            "/stopattack\n/cast [@mouseover] Frostbolt",
            "/stopattack\n/cast Frostbolt; Fireball",
            "/stopattack\n/castsequence Frostbolt, Fireball",
            "/stopattack\n/cast Frostbolt\n/cast Fireball",
            "/targetlasttarget\n/stopattack\n/cast Frostbolt",
            "#showtooltip [mod:alt] Fireball; Frostbolt\n/stopattack\n/cast Frostbolt",
            "/stopattack\n/cast Frostbolt(Rank 0)",
        }) do
            meta.body = body
            assert.is_nil((H.Hekili:WandStopCastMacroSpell(SLOT)), body)
            assert.is_false(H.Hekili:BindingCastsRecommendedRank("frostbolt", KEY), body)
            assert.is_false(H.Hekili:BindingCastsRecommendedRank("frostbolt_rank_1", KEY), body)
        end
    end)

    it("only verifies registered rank-aware families for a literal wand-stop macro", function()
        local H, meta = macroMage({ 116, 133, 2136 })
        meta.body = "/stopattack\n/cast Fireball"
        assert.are.same({ 133, true, true }, { H.Hekili:WandStopCastMacroSpell(SLOT) })
        assert.is_true(H.Hekili:BindingCastsRecommendedRank("fireball", KEY))
        meta.body = "/stopattack\n/cast Fire Blast"
        local spell, _, attempted = H.Hekili:WandStopCastMacroSpell(SLOT)
        assert.is_nil(spell)
        assert.is_true(attempted)
        assert.is_false(H.Hekili:BindingCastsRecommendedRank("fireball", KEY))
    end)

    it("does not infer the cast or rank when the slot label, body or spellbook data cannot be verified", function()
        local H, meta = macroMage({ 116, 205 })
        meta.body, meta.feedback = "/stopattack\n/cast Frostbolt(Rank 1)", 116
        local function unavailable(reason)
            assert.is_nil((H.Hekili:WandStopCastMacroSpell(SLOT)), reason)
            assert.is_false(H.Hekili:BindingCastsRecommendedRank("frostbolt_rank_1", KEY), reason)
        end
        assert.is_true(H.Hekili:BindingCastsRecommendedRank("frostbolt_rank_1", KEY))
        meta.characterName = meta.accountName
        H.Fire("UPDATE_MACROS")
        unavailable("duplicate macro labels")
        meta.characterName = SECRET
        H.Fire("UPDATE_MACROS")
        unavailable("unreadable competing label")
        meta.characterName = "Other button"
        H.Fire("UPDATE_MACROS")
        meta.label = nil
        unavailable("missing slot label")
        meta.label, meta.body = meta.accountName, SECRET
        unavailable("unreadable body")
        meta.body, meta.ranks[116] = "/stopattack\n/cast Frostbolt(Rank 1)", SECRET
        unavailable("unreadable rank")
        meta.ranks[116], meta.missingSpell = "Rank 1", true
        unavailable("missing spellbook entry")
        meta.missingSpell, meta.unreadableSpell = false, true
        unavailable("unreadable spell ID")
        assert.are.same({}, H.errors)
    end)
end)
