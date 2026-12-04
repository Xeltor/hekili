-- tests/Game/API/facade_spec.lua: ns.Facade (spec §7; event-facade spec §1.1): the inventory and each name's class
-- equal tools/api_inventory.txt, every name answers in its real shape, a virtual row never calls the game, a
-- passthrough is transparent, a hybrid answers the raw value unless it is secret, and the GCD numbers are bit-identical.
-- The inventory and shape cases move here from Libs/VirtualGameAPI-1.0/spec/VirtualGameAPI_spec.lua.
local load = require("Game.State.helpers.load")
local fake = require("Game.State.helpers.fake_api")
local fs = require("Game.State.helpers.fake_spec")

local INVENTORY = "tools/api_inventory.txt"

-- The inventory's names in order and their classes ("Name<TAB>class" lines).
local function readInventory()
    local names, classes = {}, {}
    for line in io.lines(INVENTORY) do
        local name, class = line:match("^(%S+)\t(%a+)%s*$")
        if name then
            names[#names + 1] = name
            classes[name] = class
        end
    end
    return names, classes
end

-- The real functions Facade.lua resolves at load, from the fake client; `calls` records any call of a kept name.
local RESOLVED = {
    "GetTime",
    "issecretvalue",
    "UnitPowerType",
    "UnitIsDead",
    "C_Spell.GetSpellCooldown",
    "C_Spell.IsSpellUsable",
    "C_Spell.GetSpellInfo",
    "C_UnitAuras.GetAuraDataBySpellName",
    "C_UnitAuras.GetAuraDataByIndex",
    "UnitCastingInfo",
    "UnitChannelInfo",
    "CreateFrame",
}

describe("ns.Facade", function()
    local names, classes, ns, Facade, VS, I, api, ctl, calls, saved, powerType, answers

    local function entry(name)
        local nsName, key = name:match("^([%w_]+)%.([%w_]+)$")
        local root = Facade.Status(name) == "display" and Facade.Display or Facade
        if nsName then
            return root[nsName] and root[nsName][key]
        end
        return root[name]
    end

    setup(function()
        names, classes = readInventory()
    end)

    before_each(function()
        api, ctl = fake.new()
        ctl.now = 1
        powerType = fs.RAGE
        api.UnitPowerType = function()
            return powerType
        end
        api.C_Spell.GetSpellInfo = function(id)
            return { name = "Spell " .. id, iconID = 1 }
        end
        calls, answers = {}, {}
        saved = {}
        -- every name in _G records a call and answers as the client does in combat (secret) unless `answers` names
        -- a plain answer; the resolved reals answer from the fake client
        for _, n in ipairs(names) do
            local nsName, key = n:match("^([%w_]+)%.([%w_]+)$")
            local f = function(...)
                calls[#calls + 1] = n
                local a = answers[n]
                if a then
                    return a(...)
                end
                return fake.SECRET
            end
            if nsName then
                saved[nsName] = saved[nsName] or rawget(_G, nsName) or false
                _G[nsName] = _G[nsName] or {}
                _G[nsName][key] = f
            else
                saved[n] = rawget(_G, n) or false
                _G[n] = f
            end
        end
        for _, n in ipairs(RESOLVED) do
            local nsName, key = n:match("^([%w_]+)%.([%w_]+)$")
            if nsName then
                _G[nsName][key] = api[nsName][key]
            else
                saved[n] = saved[n] or rawget(_G, n) or false
                _G[n] = api[n]
            end
        end
        ns = load.module()
        Facade, VS, I = ns.Facade, ns.VirtualState, ns.VirtualStateInternal
        I.Build(fs.def(fs.new(9)), 1)
        VS.Start(api)
        ctl.Tick(1)
        I.ObsLog.Clear(I.log)
        I.curSwapN = I.targetSwapN -- Start's swap was cleared unfolded: no swap waits (as the build's hook sets)
    end)

    after_each(function()
        for k, v in pairs(saved) do
            _G[k] = v or nil
        end
    end)

    it("distinguishes observed enemy debuffs from restricted or incomplete aura lists", function()
        answers.UnitExists, answers.UnitIsUnit = api.UnitExists, api.UnitIsUnit
        local unit, ids = "nameplate1", { [1822] = true }
        local harmful = {}
        ctl.exists[unit], ctl.auras[unit] = true, { HARMFUL = harmful }
        local function observed(own)
            return Facade.UnitHasObservedDebuff(unit, ids, own)
        end
        assert.is_false(observed())
        harmful[1] = { spellId = 1822, sourceUnit = "party1" }
        assert.is_true(observed())
        assert.is_false(observed(true))
        harmful[1].sourceUnit = fake.SECRET
        assert.is_nil(observed(true))
        harmful[2] = { spellId = 1822, sourceUnit = "player" }
        assert.is_true(observed(true))
        harmful[1], harmful[2] = { spellId = fake.SECRET }, nil
        assert.is_nil(observed())
        harmful[1], ctl.auraError[unit] = nil, true
        assert.is_nil(observed())
        ctl.auraError[unit], ctl.exists[unit] = false, false
        assert.is_nil(observed())
    end)

    describe("the player's projectile pull", function()
        local function cast(event, id, recipient, castID)
            castID = castID or "Cast-pull"
            if event == "SENT" then
                ctl.Fire("UNIT_SPELLCAST_SENT", "player", recipient, castID, id)
            else
                ctl.Fire("UNIT_SPELLCAST_" .. event, "player", castID, id)
            end
        end

        before_each(function()
            for _, name in ipairs({
                "UnitGUID",
                "UnitCanAttack",
                "UnitExists",
                "UnitIsPlayer",
                "UnitAffectingCombat",
                "UnitIsUnit",
            }) do
                answers[name] = api[name]
            end
            ctl.names.target, ctl.unitCombat.target = "Wolf", false
            I.Build(fs.def(fs.new(9, false, false, true)), ctl.now)
            ctl.now = 10
        end)

        it("engages only the launched bolt's living NPC and releases on its outcome", function()
            cast("SENT", fs.SPENDER_P, "Wolf")
            cast("START", fs.SPENDER_P)
            assert.is_false(Facade.TargetInPlayerCombat())
            ctl.now = 12
            cast("SUCCEEDED", fs.SPENDER_P)
            assert.are.equal(12, Facade.TargetPullInFlight())
            assert.is_true(Facade.TargetInPlayerCombat())
            ctl.now = 12.1
            ctl.guid.target = "Creature-2"
            ctl.Fire("PLAYER_TARGET_CHANGED")
            assert.is_false(Facade.TargetInPlayerCombat())
            ctl.now, ctl.guid.target = 12.2, "Creature-1"
            ctl.Fire("PLAYER_TARGET_CHANGED")
            assert.are.equal(12, Facade.TargetPullInFlight())
            for _, field in ipairs({ "dead", "friendly", "isPlayer" }) do
                ctl[field].target = true
                assert.is_nil(Facade.TargetPullInFlight(), field)
                ctl[field].target = false
            end
            ctl.now = 12.5
            ctl.Fire("UNIT_COMBAT", "target", "WOUND", "", 18, 8)
            assert.is_nil(Facade.TargetPullInFlight())
            assert.is_false(Facade.TargetInPlayerCombat())
        end)

        it("keeps a queued bolt on its original recipient even across a switch before success", function()
            cast("SENT", fs.SPENDER_P, "Wolf")
            ctl.now, ctl.guid.target = 11, "Creature-2"
            ctl.Fire("PLAYER_TARGET_CHANGED")
            cast("SUCCEEDED", fs.SPENDER_P)
            assert.is_nil(Facade.TargetPullInFlight())
            ctl.now, ctl.guid.target = 11.1, "Creature-1"
            ctl.Fire("PLAYER_TARGET_CHANGED")
            assert.are.equal(11, Facade.TargetPullInFlight())
        end)

        it("expires a travelling DoT at its flight bound even while its ticks are pending", function()
            cast("SENT", fs.SPENDER_S, "Wolf")
            cast("SUCCEEDED", fs.SPENDER_S)
            assert.are.equal(10, Facade.TargetPullInFlight())
            ctl.now = 12
            assert.is_nil(Facade.TargetPullInFlight())
        end)

        it("ends only the matching projectile pull when its first attributed outcome is a tick", function()
            local kit = fs.new(9, false, false, true)
            local dot = kit.Class.abilities.spender_m
            dot.expects, dot.velocity = "travel", 20
            I.Build(fs.def(kit), ctl.now)
            cast("SENT", fs.SPENDER_M, "Wolf")
            cast("SUCCEEDED", fs.SPENDER_M)
            local tickets = I.Tickets
            local direct = tickets.latestI
            ctl.now = 10.1
            cast("SENT", fs.SPENDER_P, "Wolf", "Cast-next")
            cast("SUCCEEDED", fs.SPENDER_P, nil, "Cast-next")
            assert.are.equal(10, Facade.TargetPullInFlight())
            ctl.now = 10.9
            ctl.Fire("UNIT_COMBAT", "target", "WOUND", "", 20, 64)
            assert.are.equal(1, tickets.done[tickets.link[direct]])
            assert.are.equal(tickets.OPEN, tickets.state[direct], "the direct outcome can still be attributed")
            assert.are.equal(10.1, Facade.TargetPullInFlight(), "only the other projectile is still flying")
        end)

        it("recognizes a hidden GUID only through the same active plate generation", function()
            ctl.guid.target, ctl.unitIs.target, ctl.exists.nameplate1 = fake.SECRET, "nameplate1", true
            ctl.Fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
            ctl.Fire("PLAYER_TARGET_CHANGED")
            cast("SENT", fs.SPENDER_P, "Wolf")
            cast("SUCCEEDED", fs.SPENDER_P)
            assert.are.equal(10, Facade.TargetPullInFlight())
            ctl.Fire("NAME_PLATE_UNIT_REMOVED", "nameplate1")
            assert.is_nil(Facade.TargetPullInFlight())
            ctl.now = 10.1
            ctl.Fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
            assert.is_nil(Facade.TargetPullInFlight(), "a returning plate cannot inherit the launch")
        end)

        it("requires an identifiable recipient, a successful launch, and a hostile projectile", function()
            for _, recipient in ipairs({ "Other", fake.SECRET, "" }) do
                cast("SENT", fs.SPENDER_P, recipient)
                cast("SUCCEEDED", fs.SPENDER_P)
                assert.is_nil(Facade.TargetPullInFlight())
            end
            ctl.exists.focus, ctl.names.focus = true, "Wolf"
            cast("SENT", fs.SPENDER_P, "Wolf")
            cast("SUCCEEDED", fs.SPENDER_P)
            assert.is_nil(Facade.TargetPullInFlight())
            ctl.exists.focus = false
            cast("SUCCEEDED", fs.SPENDER_P, nil, "Cast-unknown")
            assert.is_nil(Facade.TargetPullInFlight())
            cast("SENT", fs.SPENDER_P, "Wolf")
            cast("INTERRUPTED", fs.SPENDER_P)
            assert.is_nil(Facade.TargetPullInFlight())
            cast("SENT", fs.SPENDER_F, "Wolf")
            cast("SUCCEEDED", fs.SPENDER_F)
            assert.is_nil(Facade.TargetPullInFlight())
            cast("SENT", fs.SPENDER_N, "Wolf")
            cast("SUCCEEDED", fs.SPENDER_N)
            assert.is_nil(Facade.TargetPullInFlight())
        end)
    end)

    it("requires positive group combat evidence for a living hostile target", function()
        for _, name in ipairs({
            "UnitExists",
            "UnitCanAttack",
            "UnitIsPlayer",
            "UnitAffectingCombat",
            "UnitThreatSituation",
            "UnitIsUnit",
            "UnitInParty",
            "UnitInRaid",
        }) do
            answers[name] = api[name]
        end
        local engaged = Facade.TargetInPlayerCombat
        ctl.unitCombat.target, ctl.unitIs.targettarget = false, "player"
        assert.is_false(engaged(), "an idle mob looking at us")
        ctl.unitCombat.target = true
        assert.is_true(engaged())
        ctl.unitIs.targettarget = "pet"
        assert.is_true(engaged())
        ctl.unitIs.targettarget, ctl.inParty.targettarget = "party1", true
        assert.is_true(engaged())
        ctl.unitIs.targettarget, ctl.inParty.targettarget, ctl.inRaid.targettarget = "raid6", false, 6
        assert.is_true(engaged())
        ctl.inRaid.targettarget, ctl.unitIs.targettarget = nil, nil
        assert.is_nil(engaged(), "another group's fight")
        ctl.threat.target = 0
        assert.is_true(engaged(), "on the mob's threat table, below tanking threat")
        for _, field in ipairs({ "unitCombat", "exists", "friendly", "dead", "isPlayer" }) do
            local was = ctl[field].target
            ctl[field].target = fake.SECRET
            assert.is_nil(engaged(), field)
            ctl[field].target = was
        end
        ctl.dead.target = true
        assert.is_nil(engaged())
        ctl.dead.target, ctl.isPlayer.target = false, true
        assert.is_nil(engaged())
        ctl.isPlayer.target, ctl.friendly.target = false, true
        assert.is_nil(engaged())

        ctl.friendly.target, ctl.threat.target, ctl.unitCombat.target = false, nil, fake.SECRET
        ctl.guid.target, ctl.unitIs.target = fake.SECRET, "nameplate1"
        ctl.unitCombat.nameplate1, ctl.inRaid.nameplate1target = true, 1
        ctl.exists.nameplate1 = true
        ctl.Fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
        ctl.Fire("PLAYER_TARGET_CHANGED")
        local key = Facade.TargetMemoryKey()
        assert.is_number(key)
        assert.are.equal(I.plateID[1], key)
        assert.are_not.equal(1, key, "a stable ID is distinct from this plate's token index")
        assert.are.equal("nameplate1", Facade.TargetMemoryPlate(key))
        assert.is_true(engaged(), "matching active plate confirms the fight")
        ctl.friendly.target, ctl.dead.target, ctl.isPlayer.target = fake.SECRET, fake.SECRET, fake.SECRET
        assert.is_true(engaged(), "a matched plate can confirm hidden hostility, life and NPC status")
        ctl.dead.target = true
        assert.is_nil(engaged(), "a readable dead target overrides an earlier plate observation")
        ctl.dead.target, ctl.friendly.target = fake.SECRET, true
        assert.is_nil(engaged(), "a readable friendly target takes precedence")
        ctl.dead.target, ctl.friendly.target, ctl.isPlayer.target = false, false, false
        ctl.unitIs.target = fake.SECRET
        assert.is_nil(engaged(), "no current plain match to that plate")
        ctl.unitIs.target, ctl.inRaid.nameplate1target = "nameplate1", fake.SECRET
        assert.is_nil(engaged(), "unreadable victim cannot establish group membership")
        ctl.Fire("NAME_PLATE_UNIT_REMOVED", "nameplate1")
        assert.is_nil(engaged())

        ctl.Fire("PLAYER_TARGET_CHANGED")
        assert.is_nil(Facade.TargetMemoryKey(), "hidden GUID without a matching plate")
        ctl.unitCombat.target = false
        assert.is_false(engaged(), "the selected living enemy is idle")
        ctl.unitCombat.target, ctl.inParty.targettarget = true, true
        assert.is_true(engaged(), "the selected enemy is fighting a party member")
        ctl.inParty.targettarget = false
        assert.is_nil(engaged(), "an outsider's fight has no group witness")
        ctl.inParty.targettarget, ctl.dead.target = true, fake.SECRET
        assert.is_nil(engaged(), "a party victim alone cannot establish target eligibility")
    end)

    it("keeps exactly the inventory's names, each with its class, a reason and a function", function()
        assert.are.same(names, Facade.Inventory())
        local count = { passthrough = 0, hybrid = 0, virtual = 0, display = 0 }
        for _, n in ipairs(names) do
            local c = Facade.Status(n)
            assert.are.equal(classes[n], c, n)
            count[c] = count[c] + 1
            assert.is_function(entry(n), n)
            assert.is_string(Facade.Why(n), n)
        end
        assert.are.same({ passthrough = 134, hybrid = 51, virtual = 25, display = 3 }, count)
        assert.is_nil(Facade.Status("NotAGameFunction"))
    end)

    it("checks roster roles, main tank assignments and raid encounters with restricted values", function()
        answers.UnitGroupRolesAssigned = api.UnitGroupRolesAssigned
        answers.GetPartyAssignment = api.GetPartyAssignment
        answers["C_InstanceEncounter.IsEncounterInProgress"] = api.C_InstanceEncounter.IsEncounterInProgress
        assert.are.equal("NONE", Facade.GroupRole("raid9"))
        ctl.groupRoles.raid9 = "HEALER"
        assert.are.equal("HEALER", Facade.GroupRole("raid9"))
        ctl.mainTank.raid9 = true
        assert.are.equal("TANK", Facade.GroupRole("raid9"))
        ctl.mainTank.raid9 = fake.SECRET
        assert.is_nil(Facade.GroupRole("raid9"))
        ctl.groupRoles.raid9 = "TANK"
        assert.are.equal("TANK", Facade.GroupRole("raid9"))
        ctl.mainTank.raid9, ctl.groupRoles.raid9 = nil, fake.SECRET
        assert.is_nil(Facade.GroupRole("raid9"))
        assert.is_false(Facade.C_InstanceEncounter.IsEncounterInProgress())
        ctl.encounterInProgress = true
        assert.is_true(Facade.C_InstanceEncounter.IsEncounterInProgress())
        ctl.encounterInProgress = fake.SECRET
        assert.is_nil(Facade.C_InstanceEncounter.IsEncounterInProgress())
    end)

    it("recognizes a meal by localized aura name only while the player is out of combat", function()
        answers.UnitAffectingCombat = api.UnitAffectingCombat
        ctl.auras.player.HELPFUL = { { spellId = 470369, name = "Spell 433" } }
        assert.is_true(Facade.PlayerEatingOrDrinking())
        ctl.auras.player.HELPFUL[1] = { spellId = 446714, name = "Spell 430" }
        assert.is_true(Facade.PlayerEatingOrDrinking())
        ctl.auras.player.HELPFUL[1] = { spellId = 1294007, name = "Well Fed" }
        assert.is_false(Facade.PlayerEatingOrDrinking())
        ctl.auraError.player = true
        assert.is_nil(Facade.PlayerEatingOrDrinking())
        ctl.combat = true
        assert.is_nil(Facade.PlayerEatingOrDrinking())
    end)

    it("uses only readable, living group member health for emergency threat recovery", function()
        answers.UnitHealth, answers.UnitHealthMax, answers.UnitExists =
            api.UnitHealth, api.UnitHealthMax, api.UnitExists
        ctl.exists.party2, ctl.unitHealth.party2, ctl.unitHealthMax.party2 = true, 240, 1000
        assert.are.equal(0.24, Facade.GroupMemberHealthFraction("party2"))
        ctl.dead.party2 = true
        assert.is_nil(Facade.GroupMemberHealthFraction("party2"))
        ctl.dead.party2, ctl.unitHealth.party2 = false, fake.SECRET
        assert.is_nil(Facade.GroupMemberHealthFraction("party2"))
        ctl.unitHealth.party2, ctl.unitHealthMax.party2 = 240, fake.SECRET
        assert.is_nil(Facade.GroupMemberHealthFraction("party2"))
        assert.is_nil(Facade.GroupMemberHealthFraction("target"))
        assert.is_nil(Facade.GroupMemberHealthFraction("raid30"))
    end)

    it("allows native helpful self-casts on an enemy, on the player or with no target", function()
        for _, n in ipairs({ "GetCVar", "GetModifiedClick", "UnitExists", "UnitIsUnit", "UnitCanAttack" }) do
            answers[n] = api[n]
        end
        local can = Facade.CanSelfCastHelpfulSpell
        ctl.exists.target = false
        assert.is_true(can())
        ctl.exists.target = true
        assert.is_true(can())
        ctl.friendly.target = true
        assert.is_false(can(), "a normal key would heal the selected ally")
        ctl.unitIs.target, ctl.cvars.autoSelfCast = "player", "0"
        assert.is_true(can(), "the player is explicitly selected")
        ctl.unitIs.target, ctl.friendly.target = nil, false
        assert.is_false(can(), "auto self-cast is disabled on an enemy")
        ctl.cvars.autoSelfCast = "1"
        ctl.exists.target = fake.SECRET
        assert.is_false(can(), "unknown target")
        ctl.exists.target, ctl.friendly.target = true, fake.SECRET
        assert.is_false(can(), "unknown hostility")
    end)

    it("holds a native self-heal when another recipient could receive its keypress", function()
        for _, n in ipairs({ "GetCVar", "GetModifiedClick", "UnitExists", "UnitIsUnit", "UnitCanAttack" }) do
            answers[n] = api[n]
        end
        local can = Facade.CanSelfCastHelpfulSpell
        ctl.exists.mouseover, ctl.friendly.mouseover = true, true
        assert.is_true(can(), "mouseover casting disabled")
        ctl.cvars.enableMouseoverCast = "1"
        assert.is_false(can(), "another friendly mouseover precedes self-cast")
        ctl.friendly.mouseover = false
        assert.is_true(can(), "a pure heal cannot go to a hostile mouseover")
        ctl.exists.focus, ctl.friendly.focus = true, true
        assert.is_true(can(), "no focus-cast chord")
        ctl.modifiedClicks.FOCUSCAST = "SHIFT"
        assert.is_false(can(), "the pressed binding may include the focus modifier")
        ctl.unitIs.focus = "player"
        assert.is_true(can())
        for _, unit in ipairs({ "softfriend", "softinteract" }) do
            ctl.exists[unit], ctl.friendly[unit] = true, true
            assert.is_false(can(), unit)
            ctl.exists[unit] = false
        end
    end)

    it("never calls the game for a virtual row's answer", function()
        for _, n in ipairs(names) do
            if classes[n] == "virtual" and n ~= "CreateFrame" then
                assert.has_no.errors(function()
                    entry(n)("target", 1)
                end, n)
            end
        end
        assert.are.same({}, calls)
        assert.are.same({ false, true }, { Facade.UnitInRange("party1") })
        assert.is_nil(Facade.CombatLogGetCurrentEventInfo())
        assert.is_nil(Facade.C_Spell.GetSpellLossOfControlCooldown(1))
    end)

    it("answers a display row raw from Facade.Display only, untraced (Modern spec §4, plan ruling 5)", function()
        assert.is_nil(Facade.C_Spell.GetSpellCooldownDuration)
        local n = #calls
        assert.is_true(rawequal(fake.SECRET, Facade.Display.C_Spell.GetSpellCooldownDuration(7, true)))
        assert.are.equal(n + 1, #calls)
        assert.are.equal("C_Spell.GetSpellCooldownDuration", calls[#calls])
        assert.is_nil(Facade.counts["C_Spell.GetSpellCooldownDuration"])
        assert.is_truthy(Facade.Why("C_Spell.GetSpellCooldownDuration"):find("widget", 1, true))
    end)

    it(
        "answers resources: UnitPower is est, lo (a continuous resource's fraction kept), hi; swing regen 0 in and out of combat",
        function()
            I.Sources.Direct(VS.Obs.Usable, 5, 3, 1, 0) -- spender_c usable: rage >= 10
            I.Fold(5, false)
            ctl.now = 5
            local hi = VS.Power(fs.RAGE, 5).hi -- the belief's ceiling (rage errs upward: 100 here)
            assert.are.same({ 10, 10, hi }, { Facade.UnitPower("player", fs.RAGE) }) -- est, lo, hi (border batch 2)
            assert.are.same({ 10, 10, hi }, { Facade.UnitPower("player") })
            assert.are.same({ 0 }, { Facade.UnitPower("target", fs.RAGE) })
            local power, asked = VS.Power, nil
            VS.Power = function(pt, t)
                asked = pt
                return power(pt, t)
            end
            powerType = fake.SECRET -- a secret UnitPowerType reads as power type 0, never flows on
            Facade.UnitPower("player")
            VS.Power = power
            assert.are.equal(0, asked)
            VS.Power = function()
                return { est = 98.6, lo = 31.8, hi = 99 }
            end
            -- slot 2 is lo: rage too (G4's est exception is gone), a swing's steps make it whole; slots 1 and 3 the band
            assert.are.same({ 98.6, 31, 99 }, { Facade.UnitPower("player", fs.RAGE) })
            -- the fraction stays, or a continuous resource's wait jumps by up to 1 / regen a tick
            assert.are.same({ 98.6, 31.8, 99 }, { Facade.UnitPower("player", 3) })
            -- a short answer's cap is a ceiling: the read sits a whole unit under it, any cost's (39.97's cap is 39.96)
            VS.Power = function()
                return { est = 39.99, lo = 39.99, capped = true }
            end
            assert.is_true((select(2, Facade.UnitPower("player", 3))) <= 39)
            VS.Power = function()
                return { est = 39.96, lo = 39.96, capped = true }
            end
            assert.is_true((select(2, Facade.UnitPower("player", 3))) <= 38.97)
            VS.Power = function()
                return { est = 0.49, lo = 0.49, capped = true }
            end
            assert.are.same({ 0.49, 0 }, { Facade.UnitPower("player", 3) }) -- the cap shapes lo alone (the stub has no hi)
            local regen = VS.Regen
            VS.Regen = function()
                return { est = 33 } -- a mana rate: a whole unit alone is under the 0.05 s of a shown-ready wait
            end
            VS.Power = function()
                return { est = 120.99, lo = 120.99, capped = true }
            end
            assert.is_true((121 - select(2, Facade.UnitPower("player", 3))) / 33 > 0.05)
            VS.Regen = regen
            VS.Power = function()
                return { est = 24.7, lo = 24.7, capped = true, capB = 24.39 } -- inside the ready wait: past it, no deeper
            end
            assert.are.equal(24.39, (select(2, Facade.UnitPower("player", 3))))
            VS.Power = function()
                return { est = 24.2, lo = 24.2, capped = true, capB = 24.39 } -- already under the band
            end
            assert.are.equal(24.2, (select(2, Facade.UnitPower("player", 3))))
            VS.Power = function()
                return { est = 39.99, lo = 39.99, capped = false } -- a measured fraction keeps it
            end
            assert.are.equal(39.99, (select(2, Facade.UnitPower("player", 3))))
            VS.Power = power
            -- (border batch 2) the client's pair, then the belief's: the window's end (nil for a type without one),
            -- the stepped decay's anchor, the rate of hits on the player
            assert.are.same({ 0, 0, nil, 0, 0 }, { Facade.GetPowerRegenForPowerType(fs.RAGE) }) -- out of combat too: no swings (G3)
            ctl.Fire("PLAYER_REGEN_DISABLED")
            assert.are.same({ 0, 0, nil, 0, 0 }, { Facade.GetPowerRegenForPowerType(fs.RAGE) })
            assert.are.equal(5, select("#", Facade.GetManaRegen()))
            local fsr, anchor, taken = VS.FsrUntil, VS.DecayAnchor, VS.TakenRate
            VS.FsrUntil = function(pt)
                return pt == 0 and 12.5 or nil
            end
            VS.DecayAnchor = function(pt)
                return pt == fs.RAGE and 7 or 0
            end
            VS.TakenRate = function(pt, t)
                return pt == fs.RAGE and t == 5 and 0.4 or 0 -- asked at now, never at a simulated time
            end
            assert.are.same({ 0, 0, nil, 7, 0.4 }, { Facade.GetPowerRegenForPowerType(fs.RAGE) })
            assert.are.same({ 12.5, 0, 0 }, { select(3, Facade.GetManaRegen()) })
            VS.FsrUntil, VS.DecayAnchor, VS.TakenRate = fsr, anchor, taken
            -- (border batch 2) UnitPowerMax: the client's while plain, the belief's when secret; then the pool's base
            -- power, nil until a percent-of-base cost read taught it
            assert.are.same({ 100 }, { Facade.UnitPowerMax("player", fs.RAGE) }) -- secret: the belief's declared maximum
            answers.UnitPowerMax = function()
                return 110
            end
            assert.are.same({ 110 }, { Facade.UnitPowerMax("player", fs.RAGE) })
            local base = VS.BasePower
            VS.BasePower = function(pt)
                return pt == fs.RAGE and 219 or nil
            end
            assert.are.same({ 110, 219 }, { Facade.UnitPowerMax("player", fs.RAGE) })
            assert.are.same({ 110 }, { Facade.UnitPowerMax("pet", fs.RAGE) }) -- another unit: no base
            VS.BasePower = base
            -- (border batch 2) UnitThreatSituation: the client's status while plain, nothing when secret; then the
            -- hostiles attacking someone else
            assert.are.same({ nil, 0 }, { Facade.UnitThreatSituation("player", "target") }) -- secret: no status
            answers.UnitThreatSituation = function()
                return 3
            end
            local loose = VS.LooseEnemies
            VS.LooseEnemies = function()
                return 2
            end
            assert.are.same({ 3, 2 }, { Facade.UnitThreatSituation("player", "target") })
            VS.LooseEnemies = loose
        end
    )

    it("answers health, speed, haste and stats in the real shapes", function()
        assert.are.equal(100, Facade.UnitHealth("target"))
        assert.are.equal(100, Facade.UnitHealthMax("target"))
        ctl.Fire("PLAYER_REGEN_DISABLED")
        answers.UnitHealthMax = function()
            return 624
        end
        assert.are.equal(624, Facade.UnitHealthMax("player")) -- plain in combat [probe 2026-10-16]: passed through
        answers.UnitHealthMax, I.healthMax = nil, 500 -- secret: the belief's last plain read
        assert.are.equal(500, Facade.UnitHealthMax("player"))
        local n = #calls
        Facade.UnitHealthMax("target")
        assert.are.equal(n, #calls) -- the target's is never read
        ctl.dead.nameplate4 = true
        assert.are.equal(0, Facade.UnitHealth("nameplate4"))
        assert.are.equal(100, Facade.UnitHealth("nameplate5"))
        assert.are.same({ 0, 7, 7, 4.72 }, { Facade.GetUnitSpeed("player") })
        assert.are.same({ 0, 0, 0, 0 }, { Facade.GetUnitSpeed("target") })
        assert.are.same({ 2, nil }, { Facade.UnitAttackSpeed("target") })
        -- (border batch 2) the player's main and off (slot 2 stays `off`), then the swing of each hand the game paid
        -- that the floor has not, the parry-haste pull and its swing, then each hand's latest swing in this combat
        local pending, pull, last, start = VS.SwingPending, VS.SwingPull, VS.LastSwing, I.combatT
        VS.SwingPending = function(hand)
            return hand == 1 and 7.5 or 0
        end
        VS.SwingPull = function(hand)
            return hand == 1 and 0.4 or 0, hand == 1 and 7.5 or 0
        end
        VS.LastSwing = function(hand)
            return hand == 1 and 7.5 or 6
        end
        I.combatT = 5
        assert.are.same({ 7.5, 0, 0.4, 7.5, 7.5, 6 }, { select(3, Facade.UnitAttackSpeed("player")) })
        I.combatT = 7
        assert.are.same({ 7.5, 0, 0.4, 7.5, 7.5, 0 }, { select(3, Facade.UnitAttackSpeed("player")) })
        I.combatT = 0
        assert.are.same({ 7.5, 0, 0.4, 7.5, 0, 0 }, { select(3, Facade.UnitAttackSpeed("player")) })
        assert.are.equal(2, select("#", Facade.UnitAttackSpeed("target"))) -- another unit: no trailing values
        VS.SwingPending, VS.SwingPull, VS.LastSwing, I.combatT = pending, pull, last, start
        assert.are.equal(7, select("#", Facade.UnitDamage("player")))
        -- (batch 1 review) GetShieldBlock has a row: stat("GetShieldBlock") in a pack no longer answers zeros
        assert.are.equal(0, Facade.GetShieldBlock()) -- secret: Stat()'s cache, nothing read yet
        answers.GetShieldBlock = function()
            return 31
        end
        assert.are.equal(31, Facade.GetShieldBlock())
        assert.are.equal(0, Facade.GetMeleeHaste())
        assert.are.same({ false, "", 0, 0, 0 }, { Facade.GetTotemInfo(1) })
    end)

    it("answers auras through shared AuraData tables in AuraUtil's order", function()
        I.AuraModel(1, 1, 5, 125, 1, 5, VS.Obs.CastSuccess, false)
        ctl.now = 6
        local a = Facade.C_UnitAuras.GetBuffDataByIndex("player", 1)
        assert.are.same({ fs.SPENDER_A, 125, 120, 1, "player" }, {
            a.spellId,
            a.expirationTime,
            a.duration,
            a.applications,
            a.sourceUnit,
        })
        assert.are.equal(a, Facade.C_UnitAuras.GetBuffDataByIndex("player", 1)) -- shared, not allocated per call
        assert.is_nil(Facade.C_UnitAuras.GetBuffDataByIndex("player", 2))
        assert.are.equal(fs.SPENDER_A, Facade.C_UnitAuras.GetPlayerAuraBySpellID(fs.SPENDER_A).spellId)
        local seen = 0
        Facade.AuraUtil.ForEachAura("player", "HELPFUL", nil, function(aura)
            seen = seen + aura.spellId
        end, true)
        assert.are.equal(fs.SPENDER_A, seen)
        local found = select(
            10,
            Facade.AuraUtil.FindAura(function(_, _, _, ...)
                return select(10, ...) == fs.SPENDER_A
            end, "player", "HELPFUL")
        )
        assert.are.equal(fs.SPENDER_A, found)
    end)

    it("C_Spell.IsSpellInRange asks by the known rank's ID; a secret answer is nil, true (read as in range)", function()
        local asked
        local function all(...)
            return { n = select("#", ...), ... }
        end
        answers["C_Spell.IsSpellInRange"] = function(id, unit)
            asked = id
            return unit == "target"
        end
        ctl.known[fs.SPENDER_C_R2] = true
        ctl.Fire("SPELLS_CHANGED")
        assert.are.same({ n = 1, true }, all(Facade.C_Spell.IsSpellInRange(fs.SPENDER_C, "target")))
        assert.are.equal(fs.SPENDER_C_R2, asked)
        assert.are.same({ n = 1, false }, all(Facade.C_Spell.IsSpellInRange(424242, "focus"))) -- untracked: its own ID
        assert.are.equal(424242, asked)
        answers["C_Spell.IsSpellInRange"] = function() end -- the client's plain nil: nil alone
        assert.are.same({ n = 1 }, all(Facade.C_Spell.IsSpellInRange(fs.SPENDER_C, "target")))
        answers["C_Spell.IsSpellInRange"] = nil -- secret
        assert.are.same({ n = 2, nil, true }, all(Facade.C_Spell.IsSpellInRange(fs.SPENDER_C, "target")))
    end)

    it("returns the same two GCD numbers for the GCD spell and a GCD-locked spell, surviving the round trip", function()
        for _ = 1, 500 do
            local t = math.random() * 1e6
            I.Sources.Direct(VS.Obs.Cooldown, t, 0, 1, 1)
            I.Fold(t, false)
            ctl.now = t + 0.1
            local g = Facade.C_Spell.GetSpellCooldown(29515)
            local gs, gd = g.startTime, g.duration
            assert.are.equal(gs, (gs + gd) - gd)
            ctl.cooldown[fs.SPENDER_C] = { isActive = true, isOnGCD = true }
            local c = Facade.C_Spell.GetSpellCooldown(fs.SPENDER_C)
            assert.are.same({ gs, gd }, { c.startTime, c.duration })
            I.Sources.Direct(VS.Obs.Cooldown, t + 1.5, 0, 0, 1)
            I.Fold(t + 1.5, false)
        end
    end)

    it("uses the plain GCD timing when a GCD-locked spell's own times are secret", function()
        local start, duration = 1005.2, 1.5
        I.Sources.Direct(VS.Obs.Cooldown, start, 0, 1, 1)
        I.Fold(start, false)
        ctl.now = start + 0.1
        ctl.cooldown[I.GCD_SPELL] = { startTime = start, duration = duration, isActive = true, isOnGCD = false }
        ctl.cooldown[fs.SPENDER_C] = {
            startTime = fake.SECRET,
            duration = fake.SECRET,
            isActive = true,
            isOnGCD = true,
        }
        local spell = Facade.C_Spell.GetSpellCooldown(fs.SPENDER_C)
        assert.are.same({ start, duration, true }, { spell.startTime, spell.duration, spell.isOnGCD })
        assert.is_false(Facade.C_Spell.GetSpellCooldown(I.GCD_SPELL).isOnGCD)
    end)

    it("answers a cooldown from the belief and the plain flag", function()
        I.CooldownModel(3, 40, 30, 10, VS.Obs.CastSuccess)
        ctl.now = 20
        ctl.cooldown[fs.SPENDER_C] = { isActive = true, isOnGCD = false }
        local c = Facade.C_Spell.GetSpellCooldown(fs.SPENDER_C)
        assert.are.same({ 10, 30, true }, { c.startTime, c.duration, c.isActive })
        assert.is_nil(Facade.C_Spell.GetSpellCharges(fs.SPENDER_C))
    end)

    it("lets a live cooldown flag override a believed-ready tracked cooldown", function()
        I.CooldownModel(3, 15, 30, 5, VS.Obs.CastSuccess) -- learned length 30, ready since 15
        ctl.now = 20
        local c = Facade.C_Spell.GetSpellCooldown(fs.SPENDER_C)
        assert.are.same({ 0, 0, false }, { c.startTime, c.duration, c.isActive })
        ctl.cooldown[fs.SPENDER_C] = { isActive = true, isOnGCD = false }
        c = Facade.C_Spell.GetSpellCooldown(fs.SPENDER_C)
        assert.are.same({ 20, I.CD_PROBE, true }, { c.startTime, c.duration, c.isActive })
    end)

    it("keeps an active cooldown unavailable before its first observed cast or cooldown event", function()
        for _, spell in ipairs({ fs.SPENDER_C, 999999 }) do
            ctl.cooldown[spell] = {
                startTime = fake.SECRET,
                duration = fake.SECRET,
                isActive = true,
                isOnGCD = false,
            }
            for _, t in ipairs({ 10, 10.4, 20 }) do
                ctl.now = t
                local c = Facade.C_Spell.GetSpellCooldown(spell)
                assert.are.same({ t, I.CD_PROBE, true, false }, { c.startTime, c.duration, c.isActive, c.isOnGCD })
            end
            ctl.cooldown[spell].isActive = false
            local c = Facade.C_Spell.GetSpellCooldown(spell)
            assert.are.same({ 0, 0, false }, { c.startTime, c.duration, c.isActive })
        end
    end)

    it("keeps a probed cooldown's start positive when its registered length exceeds uptime", function()
        ctl.now = 10
        ctl.cooldown[fs.SPENDER_C] = { isActive = true, isOnGCD = false }
        I.ab.cdLen[3] = 60
        I.Sources.Direct(VS.Obs.Cooldown, 10, 3, 0)
        I.Fold(10, false)
        I.Settle(10)
        local c = Facade.C_Spell.GetSpellCooldown(fs.SPENDER_C)
        assert.is_true(c.startTime > 0)
        assert.are.equal(10 + I.CD_PROBE, c.startTime + c.duration)
    end)

    it("keeps the observed cooldown end's queue tolerance without trusting an expired probe", function()
        I.CooldownModel(3, 40, 30, 10, VS.Obs.CastSuccess)
        ctl.cooldown[fs.SPENDER_C] = { isActive = true, isOnGCD = false }
        for _, t in ipairs({ 40, 40.005 }) do
            ctl.now = t
            local c = Facade.C_Spell.GetSpellCooldown(fs.SPENDER_C)
            assert.are.same({ 0, 0 }, { c.startTime, c.duration })
        end
        I.Sources.Direct(VS.Obs.Cooldown, 40.2, 3, 0)
        I.Fold(40.2, false)
        I.Settle(40.2)
        ctl.now = 40.2 + I.CD_PROBE
        local c = Facade.C_Spell.GetSpellCooldown(fs.SPENDER_C)
        assert.are.same({ ctl.now, I.CD_PROBE }, { c.startTime, c.duration })
    end)

    it("answers the ready shape when the plain flag says ready though the belief still runs", function()
        I.CooldownModel(3, 40, 30, 10, VS.Obs.CastSuccess)
        ctl.now = 39.6 -- the belief's expiry lags the client's by a poll
        ctl.cooldown[fs.SPENDER_C] = { isActive = false, isOnGCD = false }
        local c = Facade.C_Spell.GetSpellCooldown(fs.SPENDER_C)
        assert.are.same({ 0, 0, false }, { c.startTime, c.duration, c.isActive })
    end)

    it("passes the player's own casts through and answers the target's from TargetCast", function()
        ctl.casting = { 1000, 2500 }
        assert.are.equal(1000, select(4, Facade.UnitCastingInfo("player")))
        assert.is_nil(Facade.UnitCastingInfo("target"))
        ctl.now = 10
        ctl.Fire("UNIT_SPELLCAST_START", "target", fake.SECRET, fake.SECRET, 77)
        ctl.Tick(10)
        I.Fold(10, false)
        local name, _, _, s, e, _, bar, notKick = Facade.UnitCastingInfo("target")
        assert.are.same(
            { "Casting", 10000, (10 + I.TARGET_CAST_DEFAULT) * 1000, 77, true },
            { name, s, e, bar, notKick }
        )
        -- the client's castBarID slot (10th), then the trailing priming flag: false with no library watch
        assert.are.same({ 77, false }, { select(10, Facade.UnitCastingInfo("target")) })
        assert.is_nil(Facade.UnitChannelInfo("target"))
    end)

    local function useInterruptUnitReads()
        for _, name in ipairs({
            "UnitExists",
            "UnitCanAttack",
            "UnitGUID",
            "UnitIsPlayer",
            "UnitAffectingCombat",
            "UnitThreatSituation",
            "UnitIsUnit",
            "UnitInParty",
            "UnitInRaid",
        }) do
            answers[name] = api[name]
        end
    end

    it("confirms a secret target cast through its plain bar and explicit interruptibility event", function()
        useInterruptUnitReads()
        local secret, bar = fake.SECRET, 31
        ctl.guid.target = "Creature-0-1-2-3-3840-000ABC"
        ctl.unitCombat.target, ctl.unitIs.targettarget = true, "player"
        local spell
        api.UnitCastingInfo = function()
            return secret, secret, secret, secret, secret, false, secret, secret, spell, bar
        end
        local facts = Facade.InterruptUnitFacts
        ctl.Fire("UNIT_SPELLCAST_START", "target", secret, 12345, bar)
        assert.are.same({ 3840, true, true, nil, false, 31, 12345 }, { facts("target") })
        spell = secret
        assert.are.same({ 3840, true, true, nil, false, 31 }, { facts("target") })
        ctl.Fire("UNIT_SPELLCAST_INTERRUPTIBLE", "target")
        assert.are.same({ 3840, true, true, true, false, 31 }, { facts("target") })
        ctl.Fire("UNIT_SPELLCAST_START", "target", secret, secret, bar)
        assert.are.same({ 3840, true, true, true, false, 31 }, { facts("target") }, "same bar keeps its observed flag")
        ctl.Fire("UNIT_SPELLCAST_STOP", "target", secret, secret, bar)
        assert.are.same({ 3840, true, false }, { facts("target") }, "a stale native cast does not outlive STOP")
    end)

    it("observes a plate channel before targeting, and never transfers it to a reused token", function()
        useInterruptUnitReads()
        local unit, secret = "nameplate1", fake.SECRET
        local guid = "Creature-0-1-2-3-3840-000ABC"
        ctl.guid[unit], ctl.exists[unit], ctl.unitCombat[unit], ctl.inParty.nameplate1target = guid, true, true, true
        ctl.Fire("NAME_PLATE_UNIT_ADDED", unit)
        ctl.Fire("UNIT_SPELLCAST_CHANNEL_START", unit, secret, secret, 54)
        ctl.Fire("UNIT_SPELLCAST_INTERRUPTIBLE", unit)
        local facts = Facade.InterruptUnitFacts
        assert.are.same({ 3840, true, true, true, true, 54 }, { facts(unit) })
        ctl.Fire("UNIT_SPELLCAST_CHANNEL_STOP", unit, secret, secret, secret, 52)
        assert.are.same({ 3840, true, true, true, true, 54 }, { facts(unit) }, "previous channel stopped late")

        ctl.guid.target, ctl.unitCombat.target, ctl.inParty.targettarget = guid, true, true
        ctl.Fire("PLAYER_TARGET_CHANGED")
        assert.are.same({ 3840, true, true, true, true, 54 }, { facts("target") })
        assert.is_true(Facade.TargetCastInterruptible())
        assert.are.same({ "Channeling", "", 136243, 1000, 3000, false, false, 0 }, { Facade.UnitChannelInfo("target") })
        api.UnitChannelInfo = function(alias)
            if alias == unit then
                return "Heal", "Heal", 1, 800, 7000, false, false, 12345, false, 0, 54
            end
        end
        assert.are.same(
            { "Channeling", "", 136243, 800, 7000, false, false, 12345 },
            { Facade.UnitChannelInfo("target") }
        )
        ctl.Fire("UNIT_SPELLCAST_CHANNEL_STOP", "target", secret, secret, secret, 54)
        assert.are.same({ 3840, true, false }, { facts("target") })
        assert.is_false(Facade.TargetCastInterruptible())
        assert.is_nil(Facade.UnitChannelInfo("target"))
        api.UnitChannelInfo = function() end
        ctl.Fire("NAME_PLATE_UNIT_REMOVED", unit)
        assert.is_nil(facts(unit), "a removed plate cannot be queried, even while its token still answers")
        ctl.guid[unit] = "Creature-0-1-2-3-3840-000DEF"
        ctl.Fire("NAME_PLATE_UNIT_ADDED", unit)
        assert.are.same({ 3840, true, false }, { facts(unit) }, "same NPC type, different unit")
    end)

    it("enumerates observed hostile mobs once per live unit and keeps restricted identity unknown", function()
        useInterruptUnitReads()
        local secret = fake.SECRET
        ctl.guid.target, ctl.unitIs.target = secret, "nameplate1"
        ctl.exists.nameplate1, ctl.guid.nameplate1 = true, secret
        ctl.exists.focus, ctl.guid.focus = true, "Creature-0-1-2-3-3840-000DEF"
        ctl.exists.nameplate2, ctl.guid.nameplate2 = true, "Creature-0-1-2-3-3840-000EF0"
        ctl.exists.nameplate3, ctl.exists.nameplate4 = true, true
        ctl.friendly.nameplate3, ctl.dead.nameplate4 = true, true
        ctl.Fire("PLAYER_FOCUS_CHANGED")
        for _, unit in ipairs({ "nameplate1", "nameplate2", "nameplate3", "nameplate4" }) do
            ctl.Fire("NAME_PLATE_UNIT_ADDED", unit)
        end
        ctl.Fire("PLAYER_TARGET_CHANGED")
        api.UnitChannelInfo = function(unit)
            if unit == "focus" then
                return "Channel", "Channel", 1, 1000, 5000, false, true, 12345, false, 0, 51
            end
        end
        local seen = {}
        Facade.ForEachInterruptUnit(function(unit)
            seen[#seen + 1] = unit
        end)
        assert.are.same({ "target", "focus", "nameplate2" }, seen)
        assert.are.same({ nil, false, false }, { Facade.InterruptUnitFacts("target") })
        assert.is_nil(Facade.InterruptUnitFacts(secret))
        assert.is_nil(Facade.InterruptUnitFacts("player"))
        local context = {}
        local found = Facade.ForEachInterruptUnit(
            function(unit, npc, engaged, casting, kickable, channel, bar, spell, ctx, active)
                assert.are.same({ "focus", 3840, false, true, false, true, 51, 12345 }, {
                    unit,
                    npc,
                    engaged,
                    casting,
                    kickable,
                    channel,
                    bar,
                    spell,
                })
                assert.are.equal(context, ctx)
                assert.is_true(active)
                return unit
            end,
            context,
            true
        )
        assert.are.equal("focus", found)

        local queried = {}
        api.UnitCastingInfo = function(unit)
            queried[#queried + 1] = unit
        end
        ctl.guid.nameplate2 = "Creature-0-1-2-3-3841-000ABC"
        Facade.ForEachInterruptUnit(function(unit)
            assert.are.equal("nameplate2", unit)
        end, nil, false, { [3841] = true })
        assert.are.same({ "nameplate2" }, queried)
    end)

    -- Library-off fallback (L1805): with interruptibility unknown, recommend no interrupt.
    it("reads a target cast as interruptible only once the client says so", function()
        local function notKick(event, channel)
            ctl.now = ctl.now + 5
            ctl.Fire(
                channel and "UNIT_SPELLCAST_CHANNEL_START" or "UNIT_SPELLCAST_START",
                "target",
                fake.SECRET,
                fake.SECRET,
                77
            )
            if event then
                ctl.Fire(event, "target")
            end
            ctl.Tick(ctl.now)
            I.Fold(ctl.now, false)
            if channel then
                return select(7, Facade.UnitChannelInfo("target"))
            end
            return select(8, Facade.UnitCastingInfo("target"))
        end
        for _, channel in ipairs({ false, true }) do
            local what = channel and "channel" or "cast"
            assert.is_true(notKick(nil, channel), what .. " unknown")
            assert.is_false(notKick("UNIT_SPELLCAST_INTERRUPTIBLE", channel), what .. " interruptible")
            -- a new cast forgets the last one's answer
            assert.is_true(notKick(nil, channel), what .. " unknown after an interruptible one")
            assert.is_true(notKick("UNIT_SPELLCAST_NOT_INTERRUPTIBLE", channel), what .. " not interruptible")
        end
    end)

    it("answers spells, power types and units nothing tracks in the real shapes, without an error", function()
        local c = Facade.C_Spell.GetSpellCooldown(999999)
        assert.are.same({ 0, 0, false }, { c.startTime, c.duration, c.isActive })
        assert.is_nil(Facade.C_Spell.GetSpellCharges(999999))
        assert.are.equal(0, Facade.UnitPower("player", 99))
        assert.are.same({ 0, 0, nil, 0, 0 }, { Facade.GetPowerRegenForPowerType(99) })
        assert.are.same({ 0 }, { Facade.UnitPowerMax("player", 99) }) -- secret: the belief's maximum (none); no base
        assert.is_nil(Facade.C_UnitAuras.GetPlayerAuraBySpellID(999999))
        assert.is_nil(Facade.C_UnitAuras.GetBuffDataByIndex("focus", 1))
        assert.are.equal(0, Facade.UnitSpellHaste("target"))
    end)

    it("passes a passthrough's arguments and every result through unchanged", function()
        local got
        answers.GetInstanceInfo = function(...)
            got = { ... }
            return "Map", "party", 1, "Normal", 5, 0, false, 33, 5
        end
        assert.are.same({ "Map", "party", 1, "Normal", 5, 0, false, 33, 5 }, { Facade.GetInstanceInfo("x", 2) })
        assert.are.same({ "x", 2 }, got)
        assert.are.equal(9, select("#", Facade.GetInstanceInfo()))
        assert.are.equal(fake.SECRET, Facade.UnitClass("target")) -- transparent: a secret is the trace's to count
    end)

    it("answers a hybrid's raw value while it is plain and the policy's once it is secret", function()
        answers.GetHaste = function()
            return 12.5
        end
        assert.are.equal(12.5, Facade.GetHaste())
        answers.GetHaste = nil
        assert.are.equal(0, Facade.GetHaste()) -- secret: Haste()
        answers.UnitAttackSpeed = function(unit)
            return unit == "target" and 2.4 or nil
        end
        assert.are.equal(2.4, Facade.UnitAttackSpeed("target"))
        ctl.cooldown[fs.SPENDER_C] = { startTime = 5, duration = 10, isActive = true, isOnGCD = false }
        assert.are.equal(ctl.cooldown[fs.SPENDER_C], Facade.C_Spell.GetSpellCooldown(fs.SPENDER_C)) -- plain times: the client's
        answers["C_Spell.GetSpellCharges"] = function()
            return nil -- not a charge spell
        end
        assert.is_nil(Facade.C_Spell.GetSpellCharges(fs.SPENDER_C))
        local secretTimes = { currentCharges = 1, cooldownStartTime = fake.SECRET, cooldownDuration = fake.SECRET }
        answers["C_Spell.GetSpellCharges"] = function()
            return secretTimes
        end
        local charges = VS.Charges
        VS.Charges = function() -- no fake ability has charges: a belief of two
            return { est = 2 }, { est = 0 }
        end
        local ch = Facade.C_Spell.GetSpellCharges(fs.SPENDER_C) -- secret times: Charges()
        VS.Charges = charges
        assert.are_not.equal(secretTimes, ch)
        assert.are.equal(2, ch.currentCharges)
        ctl.cooldown[fs.SPENDER_C] =
            { startTime = fake.SECRET, duration = fake.SECRET, isActive = false, isOnGCD = false }
        local cd = Facade.C_Spell.GetSpellCooldown(fs.SPENDER_C) -- secret times: the cooldown policy
        assert.are_not.equal(ctl.cooldown[fs.SPENDER_C], cd)
        assert.are.equal("number", type(cd.startTime))
        ctl.casting = { 1000, 2500 }
        assert.are.equal(1000, select(4, Facade.UnitCastingInfo("player"))) -- the player's plain cast: the client's
        ctl.casting = { fake.SECRET, fake.SECRET }
        assert.is_nil(Facade.UnitCastingInfo("player")) -- a secret player cast reads as none
    end)

    it("makes a passthrough the client lacks a virtual row answering nothing", function()
        local was = _G.HasOverrideActionBar
        _G.HasOverrideActionBar = nil
        local ns2 = load.module()
        _G.HasOverrideActionBar = was
        assert.are.equal("virtual", ns2.Facade.Status("HasOverrideActionBar"))
        assert.are.equal(0, select("#", ns2.Facade.HasOverrideActionBar()))
    end)

    it(
        "names the GCD by one constant: Forever's GCD spell, I.GCD_SPELL, and retail's GCD ID in no file an addon TOC loads",
        function()
            local retail = tostring(61303 + 1) -- retail's GCD spell, spelled so this file does not name it either
            for _, file in ipairs(require("helpers.addons").lua()) do
                local src = assert(io.open(file)):read("*a")
                assert.is_nil(src:find(retail, 1, true), file)
            end
            local spec = assert(io.open("src/Hekili/Engine/Schema/Spec/All.lua")):read("*a")
            assert.is_truthy(spec:find("global_cooldown = {\n        id = ns.GCD_SPELL,", 1, true))
            assert.are.equal(29515, I.GCD_SPELL) -- the belief's copy; the engine's is ns.GCD_SPELL (Constants.lua)
        end
    )

    it("answers empty spec slots and talent ranks in the shape upstream Hekili's code expects (decision 7)", function()
        answers["C_SpecializationInfo.GetSpecializationInfo"] = function(i)
            if i == 1 then
                return 1491, "Warrior", "", 1, "DAMAGER", 1
            end
            return 0, "", "", 0
        end
        assert.are.same(
            { 1491, "Warrior", "", 1, "DAMAGER", 1 },
            { Facade.C_SpecializationInfo.GetSpecializationInfo(1) }
        )
        assert.is_nil(Facade.C_SpecializationInfo.GetSpecializationInfo(2))
        local talent = { 0, 1011, 3 }
        local rank = VS.Talent
        VS.Talent = function(spell)
            return spell == 1011 and 2 or 0
        end
        local _, name, _, selected, _, spell, _, _, _, known, _, r = Facade.GetTalentInfoByID(talent, 1)
        local _, _, _, untaken = Facade.GetTalentInfoByID({ 0, 99999, 1 }, 1)
        VS.Talent = rank
        assert.are.same({ "", true, 1011, true, 2, false }, { name, selected, spell, known, r, untaken })
    end)

    it("aliases IsUsableSpell to C_Spell.IsSpellUsable", function()
        ctl.usable[5] = { true, false }
        assert.is_true(Facade.IsUsableSpell(5))
    end)
    -- The fake spec plus two player auras: a weapon-enchant pseudo-aura (main hand, RegisterAura's negative pseudo-ID)
    -- and a stealth aura (C4, C5); j 3 and 4.
    local ENCHANT, STEALTH = -1001, 1999
    local function buildWithEnchantAndStealth()
        local d = fs.def(fs.new(9))
        d.auras[3], d.auraIds[3] = { key = "enchant_x", id = ENCHANT, weaponEnchant = 0 }, { ENCHANT }
        d.auras[4], d.auraIds[4] = { key = "stealth_x", id = STEALTH, isStealthed = true }, { STEALTH }
        I.Build(d, 1)
    end

    it(
        "answers weapon enchants raw while plain, and from the enchant pseudo-aura once any field is secret (C4)",
        function()
            buildWithEnchantAndStealth()
            assert.are.same({}, Facade.C_Item.GetWeaponEnchantInfo(0)) -- secret, nothing believed: no enchant
            local plain = {
                { hasEnchant = true, enchantType = 0, timeLeft = 5000, charges = 0, enchantID = 7, enchantIconID = 1 },
            }
            answers["C_Item.GetWeaponEnchantInfo"] = function()
                return plain
            end
            assert.are.equal(plain, Facade.C_Item.GetWeaponEnchantInfo(0)) -- plain: the client's own table
            plain[1].timeLeft = fake.SECRET -- one secret field: the belief's answer, never the secret
            I.AuraModel(1, 3, 1, 1801, 20, 1, VS.Obs.CastSuccess, false) -- our apply cast: 30 min, 20 charges
            ctl.now = 101
            local list = Facade.C_Item.GetWeaponEnchantInfo(0)
            assert.are_not.equal(plain, list)
            assert.are.same({ true, 1700000, 20 }, { list[1].hasEnchant, list[1].timeLeft, list[1].charges })
            assert.are.equal(list, Facade.C_Item.GetWeaponEnchantInfo(0)) -- shared, not allocated per call
            assert.are.same({}, Facade.C_Item.GetWeaponEnchantInfo(1)) -- no off-hand pseudo-aura registered
            answers["C_Item.GetWeaponEnchantInfo"] = function()
                return fake.SECRET -- the whole answer secret
            end
            assert.are.equal(list, Facade.C_Item.GetWeaponEnchantInfo(0))
        end
    )

    it("answers IsStealthed raw while plain, and from the stealth aura's belief once secret (C5)", function()
        buildWithEnchantAndStealth()
        answers.IsStealthed = function()
            return true
        end
        assert.is_true(Facade.IsStealthed())
        answers.IsStealthed = nil -- secret
        assert.is_false(Facade.IsStealthed())
        I.AuraModel(1, 4, 1, math.huge, 1, 1, VS.Obs.CastSuccess, false)
        assert.is_true(Facade.IsStealthed())
    end)

    it("answers UnitCreatureFamily raw while plain and nothing once secret (C1, probe only)", function()
        answers.UnitCreatureFamily = function()
            return "Family", 1
        end
        assert.are.same({ "Family", 1 }, { Facade.UnitCreatureFamily("pet") })
        answers.UnitCreatureFamily = nil
        assert.is_nil(Facade.UnitCreatureFamily("pet")) -- never the secret
    end)

    -- The Map addon restriction (the owner's FR-1 run, 2026-11-05) hides unit identity: a secret is unknown (nil).
    it("answers UnitGUID, UnitIsUnit and UnitName raw while plain and nothing once secret (Map restriction)", function()
        answers.UnitGUID = function()
            return "Creature-1"
        end
        answers.UnitIsUnit = function()
            return false
        end
        answers.UnitName = function()
            return "Mob", "Realm"
        end
        assert.are.equal("Creature-1", Facade.UnitGUID("target"))
        assert.is_false(Facade.UnitIsUnit("targettarget", "player"))
        assert.are.same({ "Mob", "Realm" }, { Facade.UnitName("target") })
        answers.UnitGUID, answers.UnitIsUnit, answers.UnitName = nil, nil, nil -- secret
        assert.is_nil(Facade.UnitGUID("target"))
        assert.is_nil(Facade.UnitIsUnit("targettarget", "player"))
        assert.is_true(Facade.UnitIsUnit("player", "player")) -- a token is itself, secret or not
        assert.is_nil(Facade.UnitName("target"))
        for _, n in ipairs({ "UnitGUID", "UnitIsUnit", "UnitName" }) do
            assert.are.equal("hybrid", Facade.Status(n))
        end
    end)

    -- T1 (plate count plan v2 §3): UnitPhaseReason guards the plate count's phase test (Targets.lua UnitInPhase) when a
    -- restriction turns a plate's reads secret; a secret reason is unknown (nil: in phase).
    it("answers UnitPhaseReason raw while plain and nothing once secret (T1)", function()
        answers.UnitPhaseReason = function()
            return 2
        end
        assert.are.equal(2, Facade.UnitPhaseReason("nameplate1"))
        answers.UnitPhaseReason = nil -- secret
        assert.is_nil(Facade.UnitPhaseReason("nameplate1"))
        assert.are.equal("hybrid", Facade.Status("UnitPhaseReason"))
    end)

    it("answers UnitExists raw for any unit but the pet, and the belief's for a secret pet read (C1)", function()
        answers.UnitExists = function(unit)
            return unit == "target"
        end
        assert.is_true(Facade.UnitExists("target"))
        assert.is_false(Facade.UnitExists("focus"))
        answers.UnitExists = nil -- secret
        assert.is_true(api.issecretvalue(Facade.UnitExists("target"))) -- another unit: raw, as the passthrough was
        assert.is_false(Facade.UnitExists("pet")) -- the belief's: no pet observed, never the secret
        assert.is_false(api.issecretvalue(Facade.UnitExists("pet")))
    end)

    it("answers UnitRangedDamage raw while plain and the out-of-combat cache once secret (C7, probe only)", function()
        answers.UnitRangedDamage = function()
            return 2.9, 10, 20, 0, 0, 1
        end
        -- after the client's six: the belief's next ranged shot and the ranged hand's speed (border batch 2, E6)
        local shot, shotSpeed = VS.Swing(3, ctl.now).est, VS.SwingSpeed(3, ctl.now).est
        assert.are.same({ 2.9, 10, 20, 0, 0, 1, shot, shotSpeed }, { Facade.UnitRangedDamage("player") })
        answers.UnitRangedDamage = nil
        local speed, lo, hi, _, _, _, s7, s8 = Facade.UnitRangedDamage("player") -- secret: the fake's plain read at Start
        assert.are.same({ ctl.ranged[1], ctl.ranged[2], ctl.ranged[3], shot, shotSpeed }, { speed, lo, hi, s7, s8 })
    end)

    -- range plan R2 (owner amendment 2026-11-11): LibRangeCheck feeds the belief's bracket; the row answers it for
    -- the target and the library's own answer for any other unit with a plain GUID
    it(
        "LibRangeCheck.GetRange answers the target's believed bracket, fed by the library; no upper bound and unknown read as nil",
        function()
            local RC = Facade.LibRangeCheck
            local function at(d, t)
                ctl.distance.target = d
                ctl.Tick(t)
                I.Sources.RunPolls(t)
                I.Fold(t, false)
                I.Settle(t)
                return { RC:GetRange("target") }
            end
            ctl.Fire("PLAYER_TARGET_CHANGED")
            assert.are.same({}, at(fake.SECRET, 2)) -- a target, no plain range answer yet: unknown
            assert.are.same({ 15, 20 }, at(20, 3)) -- the library double's 5 yd bracket
            assert.are.same({ 0, 5 }, at(2, 4))
            assert.are.same({ 100 }, at(150, 5)) -- past the library's last check: a lower bound only
            local n = ctl.rangeLibCalls
            assert.are.same({ 100 }, { RC:GetRange("target") }) -- the belief's answer: the library is not asked again
            assert.are.equal(n, ctl.rangeLibCalls)
            ctl.Fire("PLAYER_TARGET_CHANGED")
            assert.are.same({}, at(fake.SECRET, 6)) -- a new target, every read secret: unknown again
        end
    )

    -- owner decision 2026-11-11: the library is taken as plain under the Map restriction too (probe G1 passed in the
    -- open world; its checkers are the range checks probed plain in combat), so a secret GUID is asked as well
    it("LibRangeCheck.GetRange asks the library for a plate whether its GUID is plain or secret", function()
        local RC = Facade.LibRangeCheck
        answers.UnitGUID = function(unit)
            return unit == "nameplate1" and "Creature-9" or fake.SECRET
        end
        ctl.distance.nameplate1, ctl.distance.nameplate2 = 12, 12
        ctl.exists.nameplate1, ctl.exists.nameplate2 = true, true
        -- the library's own UnitGUID read (its cache key: the unit token for a secret GUID)
        ctl.guid.nameplate1, ctl.guid.nameplate2 = "Creature-9", fake.SECRET
        assert.are.same({ 10, 15 }, { RC:GetRange("nameplate1") })
        assert.are.same({ 10, 15 }, { RC:GetRange("nameplate2") }) -- the Map restriction: asked all the same
        ctl.distance.nameplate1 = fake.SECRET -- a secret answer: nothing
        assert.are.same({}, { RC:GetRange("nameplate1") })
    end)

    it("RangeLib answers nothing, never an error, when the library raises, for the target or any other unit", function()
        ctl.distance.target, ctl.distance.nameplate1, ctl.exists.nameplate1 = 7, 7, true
        ctl.guid.nameplate1 = "Creature-9"
        answers.UnitGUID = function()
            return "Creature-9"
        end
        assert.are.same({ 5, 10 }, { Facade.RangeLib("target") })
        assert.are.same({ 5, 10 }, { Facade.RangeLib("nameplate1") })
        ctl.rangeLib = "raise"
        for _, unit in ipairs({ "target", "nameplate1" }) do
            local got
            assert.has_no.errors(function()
                got = { Facade.RangeLib(unit) }
            end)
            assert.are.same({}, got)
        end
        ctl.rangeLib, ctl.distance.target = nil, fake.SECRET
        assert.are.same({}, { Facade.RangeLib("target") })
    end)

    -- the belief stamps the target's answer with its poll's time: the library's 0.1 s cache would hand a poll the
    -- previous one's answer (a Hunter replay's off-GCD row moved by it, range plan R2 round 4)
    it("RangeLib asks the library afresh for the target at each read, past its cache", function()
        ctl.distance.target = 7
        assert.are.same({ 5, 10 }, { Facade.RangeLib("target") })
        ctl.distance.target = 12 -- the same instant: a cached answer would still say 5-10
        assert.are.same({ 10, 15 }, { Facade.RangeLib("target") })
    end)
end)
