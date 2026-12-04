-- Engine/Content.lua
-- The class content loader (restructure plan, Task 8). The Forever content lives in separate addons, all
-- load-on-demand: Hekili_Shared (the shared and race content, a dependency of every pack) and one pack per class,
-- Hekili_<Class>. Before InitializeProfile, ns.LoadContent loads Hekili_Shared itself first
-- (a class with no pack still gets the shared and race content), then the player's class pack when its TOC's
-- X-Hekili-ContentAPI is this core's CONTENT_API: the version of the content surface (the Register* API,
-- Hekili.Client, the belief's environment names), bumped only when that surface changes. So the profile's defaults
-- (GetDefaults) see the class's spec and packs. Missing pack, mismatch or failed load: one notice, shown by ns.ContentNotice at OnEnable (Hekili:Notify
-- reads the profile, which does not exist yet), and the core runs with no class spec.
-- Pattern after Taco Dog Forever's Boot.lua class-pack loader (its shared data addon is load-on-demand and loaded
-- explicitly before the class pack; a pcall'd LoadAddOn; a notice for a class without a pack).

local addon, ns = ...
local Facade = ns.Facade
local C_AddOns, UnitClass = Facade.C_AddOns, Facade.UnitClass
local Hekili = _G[addon]
local L = ns.L
local format = string.format

-- 2 (2026-10-18): the ability fields `ladder` and `missable`, Shared:RegisterStateExpr, the aura fields `overlay`,
-- `isStealthed` and `weaponEnchant`, and Hekili_Shared's main_hand_enchant and off_hand_enchant pseudo-auras.
-- 3 (2026-10-19): a resource meta's `fsr` (the five-second rule's parts) and a regen entry's `mult`.
-- 4 (2026-10-19): the `now` verb `summonTotem` (Families/Now.lua), Hekili's signature.
-- 5 (2026-10-19): the `now` verb `summonPet` (Families/Now.lua), RegisterPets' `cap` (a counted guardian), the
-- simulation's `pet.<key>.count`, the ability field `rangedSwing` and the simulation's swings.ranged_actual,
-- swings.ranged_speed, swings.ranged_projected and swing.ranged.
-- 6 (2026-10-2x): Hekili:NewClass (one kit, one spec per talent tree, ids of the core's), RegisterTalents' first field
-- is the talent tree, kit:RegisterSetting's trailing spec keys (per-spec plan).
-- 7 (2026-10-2x): kit:RetirePacks (wowsims packs plan, Task 1).
-- 8 (2026-10-20): the ability field `refundOnAvoid` and a resource meta's number `refundOnAvoid` (central fix 7): an
-- older core's RegisterResource setfenv's every meta value, and a number raises there.
--   Since then, without a bump: the ability field `spendBase` (central fix 22); an older core ignores the key and
--   prices such a cost at or above 1 as points, silently.
-- 9 (2026-10-21): the `now` verb `dismissPet` (central fix 27) and the simulation's `pet.<resource>` (the pet's power).
-- 10 (2026-10-25): Hekili:GetLocale(addon); packs ship Locales/ (Hekili.L is gone; localization plan, Task 3).
-- 11 (2026-11-05): the aura field `enchants` (an id-less aura up while a weapon carries one of its enchant IDs); an
-- older core drops such an aura from the belief silently, so it would read down forever.
-- 12 (2026-11-08): kit:RegisterSelector (a spec and its pack from the talents; Engine/Schema/Selectors.lua): an older
-- core has no such method, so the pack's load would raise.
-- 13 (2026-11-11, aura audit C2-C5): the `now` verb `removeStack`, the aura fields `consumeIcd` and `swingHaste`, the
-- reaction outcome `land`: an older core ignores the fields, raises on the verb and refuses the outcome.
-- 14 (2026-11-11, aura audit C8-C12): the `now` names `instant`, `cast_start` and `target.health`, the ability fields
-- `onLand` and `now_finish`, `spec:RegisterGcdMod`: an older core never runs the fields, reads nil for the names and
-- raises on the call.
--   Since then, without a bump: the aura field `family` (L727); an older core ignores it and keeps the Cooldown
--   Manager's entry for the family unused, as before.
--   Since then, without a bump: the `now` verb `gain`'s third argument, a roll's spread (L481); an older core ignores
--   it and shifts the floor and the top by the average too.
--   Also without a bump: the aura fields `spellHaste`, `stats` and `statsPct` (the stat split, L971); an older core
--   ignores them and holds the out-of-combat spell haste and stats through a fight, as before.
--   Also without a bump: the ability field `refundNowOnAvoid` (L1237); an older core ignores it and keeps what the
--   ability's `now` spent after an avoid, as before.
--   Also without a bump: the regen entry fields `mp5Mult` and `energize` (CN23); an older core ignores both and keeps
--   the gear and buff MP5 at x 1 under such an entry, as before.
--   Also without a bump: the ability field `onAvoid` (L1239); an older core never runs it and keeps what the cast's
--   `now` granted through an avoid, as before.
-- 15 (2026-11-16, mana-09): a cost modifier's `talent` (RegisterCostMod: a talent's rank gates it, no `aura` needed)
-- and its `pct` / `flat` as a list by rank: an older core indexes the simulation's buff table with a nil aura key
-- (raises) and ignores a list value.
--   Since then, without a bump: the `now` name `cast_id` (item-restores-09); an older core reads nil, so a ranked
--   restore credits its first rank. Also without a bump: `cast_id` while a cast success's `spend` is priced
--   (I.CostAtCast, rp-dru); an older core reads 0 there, so a ranked spend pays the top known rank.
--   Also without a bump: Hekili:NewClass's `gcd` (dry-gcd); an older core ignores it and keeps its own class clauses.
-- 16 (2026-11-18, dry-pack-api): the ability fields `ranks` (with a field's `{ byRank = values }`) and `effect`: an
-- older core registers such an ability with no id, copy, known, handler or now.
--   Also without a bump: Shared:RegisterTtdLines (lane B8; Hekili_Shared calls it only where the core has it) and the
--   ability field `ttdBelow`; an older core sends no such hint and ignores the field.
-- 17: targeted navigation abilities, target memory identity, group roles and encounter state. A Warrior
-- pack using these facilities needs a core that can distinguish a target cue from a spell recommendation.
-- 18: Hekili:NewTankRecovery, group member health measurements and per-spec leveling support.
-- 19: Shared:RegisterPriorityInterrupts and the hostile cast facts used by PvE interrupt priorities.
-- 20 (2026-11-23, def-2, L1808): the ability field `variantOf` (an older core gives the variant the spell's IDs, so
-- the original's casts would map to it), Shared:RegisterSetting and the HealthOption method (spec and shared: a
-- defensive line's health threshold slider).
--   Since then, without a bump: HealthOption's second argument (an ability key naming the slider's form, def-2 review
--   Minor 4); an older core shows the ability's name alone.
--   Also without a bump: the `now` and handler verb `lockCooldown` and the ability fields `category` and
--   `categoryCooldown` (on-use trinkets); an older core reads nil for the verb, so a use's category lock raises, and
--   ignores the fields.
-- 21 (2026-11-26, lane 6, L1827): spec:RegisterTotemSlots and a resource meta's `onTarget`, `rest` and `points`, which
-- the core no longer guesses from key names: an older core raises on the call, and this core gives an older pack's
-- combo points no target binding, its energy and mana no rest at the maximum and its element names no slot.
--   Since then, without a bump: the ability field `cooldownAfter` (cooldown on event, L2012); an older core ignores it
--   and starts the cooldown at the press, as before.
--   Also without a bump: the aura field `reapplies` (L451); an older core ignores it and strikes the light, as before.
-- 22: exactRank variants can recommend a particular trained spell rank with its own action-bar binding.
-- 23: the now verb addDebuffStack increments the target aura at impact. A core without it cannot run the Mage pack.
local CONTENT_API = 23

local done, notice = false, nil

-- LoadAddOn(name) through a pcall (some clients raise): nil when it loaded, else the notice.
local function load(name)
    local ok, loaded, reason = pcall(C_AddOns.LoadAddOn, name)
    if not ok then
        reason = loaded
    end
    if not ok or not loaded then
        return format(L["could not load %s (%s)"], name, tostring(reason))
    end
end

local function loadPack(token)
    if not token then
        return L["could not read your class at load; /reload"]
    end
    local class = token:sub(1, 1) .. token:sub(2):lower() -- WARRIOR -> Warrior
    local name = "Hekili_" .. class

    -- an addon that is not installed answers nil, or raises on some clients
    local ok, api = pcall(C_AddOns.GetAddOnMetadata, name, "X-Hekili-ContentAPI")
    if not ok or api == nil then
        return format(L["no Forever pack for %s; install %s"], class, name)
    end
    if tonumber(api) ~= CONTENT_API then
        return format(
            L["%s is for content API %s, this Hekili Forever for %s; update the older one"],
            name,
            tostring(api),
            CONTENT_API
        )
    end

    local failure = load(name)
    if failure then
        return failure
    end
    ns.PackAddon = name -- its string table labels its built-in priorities (Registry.PackLabel)
end

--- Loads the shared content and the class pack once. During OnInitialize, wait until OnEnable if the class is
--- still unavailable. A completed attempt leaves a notice for missing or incompatible content.
function ns.LoadContent(deferIfUnavailable)
    if done then
        return true
    end
    local _, token, classID = UnitClass("player")
    local hasClass = type(token) == "string" and token ~= "" and type(classID) == "number" and classID > 0
    if deferIfUnavailable and not hasClass then
        return false
    end
    done = true
    notice = load("Hekili_Shared") or loadPack(hasClass and token)
    local F = ns.Fields
    local inFile = F.failed -- read before Finish, which raises through the same fail()
    local ok, err = pcall(F.Finish)
    F.closed = true -- later registrations are unchecked (Fields.lua F.Check): never a raise in combat
    for _, msg in ipairs({ inFile or false, not ok and tostring(err) or false }) do
        if msg then
            local line = format(L["a content load check failed, so that content may be incomplete: %s"], msg)
            notice = notice and (notice .. "\n" .. line) or line
        end
    end
    if not ok then
        err = tostring(err)
        ns.Error(err)
        local handler = geterrorhandler and geterrorhandler() -- none in a headless load
        if handler then
            handler(err)
        end
    end
    return true
end

--- Shows LoadContent's notice, once (OnEnable: the profile and the notice frame exist by then).
function ns.ContentNotice()
    if notice then
        Hekili:Notify(notice)
        notice = nil
    end
end
