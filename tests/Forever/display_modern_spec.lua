-- tests/Forever/display_modern_spec.lua (Modern display phase 1 plan; spec docs/superpowers/specs/2026-10-29-modern-
-- display-design.md): Modern is a core layer over the display's own style (§5.1, M2). The styles publish an optional
-- button contract; with the toggle on, the style draws the same picks (R1) and Truth paints the real cooldown swipe,
-- the usability edge and the proc mark (R2, R3, §3.2). The client's overlay answer and GetSpellCooldownDuration are
-- faked per instance (boot wraps fake.new only while it builds the instance, so other specs' wrappers stay theirs).
local headless = require("Game.harness.headless")
local ww = require("Forever.helpers.warrior_world")
local fake = require("Game.State.helpers.fake_api")

local overlayed, durations = {}, {}
local fx = { n = 0, ignore = {} } -- GetSpellCooldownDuration: calls, and the last ignoreGCD per spell
-- The client's overlay answer for ability `key`, keyed by the ability's id: the facade asks the overlay untranslated
-- (cooldown, duration and usability are asked by the known rank: ids below).
local function lit(H, key)
    overlayed[H.Hekili.Engine.Registry.Abilities()[key].id] = true
end

local rec = {}
function rec.Show(self)
    rawset(self, "__shown", true)
end
function rec.Hide(self)
    rawset(self, "__shown", false)
end
function rec.SetShown(self, v)
    rawset(self, "__shown", v and true or false)
end
function rec.IsShown(self)
    return rawget(self, "__shown") == true
end
function rec.SetTexture(self, t)
    rawset(self, "__tex", t)
end
function rec.SetCooldown(self, start, duration)
    rawset(self, "__cdStart", start)
    rawset(self, "__cdDuration", duration)
end
function rec.SetCooldownFromDurationObject(self, dur)
    rawset(self, "__dur", dur)
end
function rec.SetSwipeColor(self, _, _, _, a)
    rawset(self, "__swipeAlpha", a)
end
function rec.SetDesaturated(self, v)
    rawset(self, "__desat", v and true or false)
end
function rec.SetVertexColor(self, r, g, b, a) -- four fields, no table: a style may tint every frame
    rawset(self, "__vr", r)
    rawset(self, "__vg", g)
    rawset(self, "__vb", b)
    rawset(self, "__va", a)
end
function rec.SetAlpha(self, a)
    rawset(self, "__alpha", a)
end
local function instrument(f)
    if f then
        for k, fn in pairs(rec) do
            rawset(f, k, fn)
        end
    end
end

-- A headless Hekili with Primary on `style` and the Modern toggle `truth` (default off); every button, texture,
-- cooldown, veil and real-swipe frame records its calls.
local function boot(style, truth, display)
    display = display or "Primary"
    for k in pairs(overlayed) do
        overlayed[k] = nil
    end
    for k in pairs(durations) do
        durations[k] = nil
    end
    fx.n = 0
    for k in pairs(fx.ignore) do
        fx.ignore[k] = nil
    end
    local saved = fake.new
    fake.new = function(...)
        local api, ctl = saved(...)
        api.C_SpellActivationOverlay.IsSpellOverlayed = function(id)
            return overlayed[id] == true
        end
        api.C_Spell.GetSpellCooldownDuration = function(id, ignoreGCD)
            fx.n = fx.n + 1
            fx.ignore[id] = ignoreGCD
            return durations[id]
        end
        return api, ctl
    end
    local H = headless.new({ character = ww.character(), pack = ww.PACK })
    fake.new = saved
    assert.are.same({}, H.loadErrors)
    H.ctl.inRange.target, H.ctl.level.target = true, 60
    H.Fire("PLAYER_TARGET_CHANGED")
    assert(headless.cycle(H, H.ctl.now + 0.2))
    -- the styles' contract is the published set as it is: the steady hold (always on for players) off on this instance
    H.ns.Output.steady = false
    local profile = H.Hekili.DB.profile
    if display == "Defensives" then
        profile.toggles.defensives.value, profile.toggles.defensives.separate = true, true
    end
    local conf = profile.displays[display]
    conf.style = style
    if conf.truth then -- Task 3 adds the field; Task 2's cases boot with it off
        conf.truth.enabled = truth == true
        conf.truth.confirm = truth == true -- the mark is off by default (owner ruling 2026-10-29); tests that boot it on want it
    end
    H.Hekili:BuildUI()
    if display == "Defensives" then
        H.Hekili:UpdateDisplayVisibility()
    end
    local d = rawget(H.env, "HekiliDisplay" .. display)
    for _, b in ipairs(d.Buttons) do
        instrument(b)
        instrument(b.Texture)
        instrument(rawget(b, "Cooldown"))
    end
    local S = d.truthState
    if S and d.truthOn then
        for _, ov in ipairs(S.ov) do
            instrument(ov.cd)
            instrument(ov.veil)
        end
    end
    return H, d
end

-- Each ability's known rank: the ID the client answers for (the facade asks it by VS.KnownID).
local function ids(H)
    local out = {}
    for k, a in pairs(H.Hekili.Engine.Registry.Abilities()) do
        out[k] = H.ns.VirtualState.KnownID(a.id)
    end
    return out
end

-- Every spell of the Warrior world usable (the fake answers unusable for a spell it was not told about).
local function usableAll(H)
    for _, id in pairs(ids(H)) do
        if type(id) == "number" and id > 0 then
            H.ctl.usable[id] = { true, false }
        end
    end
end

-- { name, seconds from now, focus tier or nil }
local SET = { { "mortal_strike", 1.0 }, { "overpower", 1.5 }, { "slam", 2.0 }, { "rend", 2.5 } }
local SET_FOCUS = { { "mortal_strike", 0.5 }, { "slam", 1.0 }, { "overpower", 2.0, 1 }, { "rend", 3.0 } }
local SET_ONE = { { "slam", 0.3 } }

local ACTIVE = { isActive = true, isOnGCD = false, startTime = fake.SECRET, duration = fake.SECRET }
local ON_GCD = { isActive = true, isOnGCD = true, startTime = fake.SECRET, duration = fake.SECRET }

local function publish(H, set, choices, display)
    display = display or "Primary"
    local abilities = H.Hekili.Engine.Registry.Abilities()
    local now = H.ctl.now
    local s, cues = H.ns.Output.Begin(display)
    for i, choice in ipairs(choices or {}) do
        cues[i], cues.n = choice, i
    end
    for i, e in ipairs(set) do
        local r = s[i]
        r.actionName, r.actionID = e[1], abilities[e[1]].id
        r.texture, r.keybind = "tex" .. i, "K" .. i
        r.time, r.exact_time, r.focus = e[2], now + e[2], e[3]
    end
    H.ns.Output.Publish(display, #set)
end

local function blank(H)
    H.ns.Output.Begin("Primary")
    H.ns.Output.Publish("Primary", 0)
end

local function frame(H, d, dt)
    H.ctl.now = H.ctl.now + dt
    d.__scripts.OnUpdate(d, dt)
end

-- Stand in for the client evaluating a curve. The secret sentinel can only be forwarded to a frame.
local function mockHealthCurves(H)
    local api = H.ns.Facade.Display
    local health = { player = 1, target = 1, pet = 1 }
    H.env.Enum.LuaCurveType = { Step = 1 }
    api.C_CurveUtil.CreateCurve = function()
        return {
            points = {},
            SetType = function(_, kind)
                assert.are.equal(1, kind)
            end,
            ClearPoints = function(self)
                self.points = {}
            end,
            AddPoint = function(self, x, y)
                self.points[#self.points + 1] = { x, y }
            end,
        }
    end
    api.UnitHealthPercent = function(unit, predicted, curve)
        assert.is_false(predicted)
        local value = assert(health[unit])
        if rawequal(value, fake.SECRET) then
            return value
        end
        local alpha
        for _, point in ipairs(curve.points) do
            if value < point[1] then
                break
            end
            alpha = point[2]
        end
        return alpha
    end
    return health
end

-- What each button shows, with its contract fields and the style's own surfaces: its cooldown as set, desaturation,
-- vertex colour, alpha and glow (the R1 parity key). b.Cooldown's shown state is left out: Truth swaps it for its real
-- swipe (R2), asserted on its own.
local function picks(d)
    local t = {}
    for c, b in ipairs(d.Buttons) do
        local cd, tex = rawget(b, "Cooldown"), b.Texture
        t[c] = {
            b:IsShown(),
            b.Action or false,
            rawget(tex, "__tex") or false,
            b.recIndex,
            b.isFocus or false,
            cd and rawget(cd, "__cdStart") or false,
            cd and rawget(cd, "__cdDuration") or false,
            rawget(tex, "__desat") or false,
            rawget(tex, "__vr") or false,
            rawget(tex, "__vg") or false,
            rawget(tex, "__vb") or false,
            rawget(tex, "__va") or false,
            rawget(b, "__alpha") or false,
            b.glowing or false,
        }
    end
    return t
end

-- The button drawing record 1 (the press icon), or 0.
local function nextButton(d)
    for c, b in ipairs(d.Buttons) do
        if b.recIndex == 1 then
            return c
        end
    end
    return 0
end

describe("the button contract (spec §5.1)", function()
    it(
        "Classic: each button's record while it draws one, 0 past the records, on a blank publish and after Clear",
        function()
            local H, d = boot("classic")
            usableAll(H)
            publish(H, SET)
            frame(H, d, 0.2)
            local n = H.Hekili.DB.profile.displays.Primary.numIcons
            for c, b in ipairs(d.Buttons) do
                assert.are.equal(c <= n and c <= #SET and c or 0, b.recIndex, "button " .. c)
                assert.is_falsy(b.isFocus)
                assert.is_falsy(b.round)
            end
            assert.are.equal(1, nextButton(d))
            publish(H, SET_ONE)
            frame(H, d, 0.2)
            assert.are.same({ 1, 0 }, { d.Buttons[1].recIndex, d.Buttons[2].recIndex })
            blank(H)
            frame(H, d, 0.2)
            for c, b in ipairs(d.Buttons) do
                assert.are.equal(0, b.recIndex, "button " .. c)
            end
            publish(H, SET)
            frame(H, d, 0.2)
            d.style.Clear(d)
            for c, b in ipairs(d.Buttons) do
                assert.are.equal(0, b.recIndex, "button " .. c)
            end
            assert.are.same({}, H.errors)
        end
    )

    it("Timeline: each cell's record and the focus cell; cell 1 is round", function()
        local H, d = boot("timeline")
        usableAll(H)
        publish(H, SET_FOCUS)
        frame(H, d, 0.2)
        local T = d.styleFrames.timeline
        assert.is_true(T.focused)
        for c, b in ipairs(d.Buttons) do
            assert.are.equal(T.rec[c], b.recIndex, "cell " .. c)
            assert.are.equal(c == 1, b.isFocus == true, "cell " .. c)
        end
        assert.are.equal(3, d.Buttons[1].recIndex) -- the flagged record in the now circle
        assert.are.equal(T.press, nextButton(d))
        assert.is_true(d.Buttons[1].round)
        assert.is_falsy(d.Buttons[2].round)
        publish(H, SET)
        frame(H, d, 0.2)
        assert.is_false(d.Buttons[1].isFocus)
        blank(H)
        frame(H, d, 0.2)
        for c, b in ipairs(d.Buttons) do
            assert.are.equal(0, b.recIndex, "cell " .. c)
            assert.is_false(b.isFocus, "cell " .. c)
        end
        publish(H, SET)
        frame(H, d, 0.2)
        d.style.Clear(d)
        for c, b in ipairs(d.Buttons) do
            assert.are.equal(0, b.recIndex, "cell " .. c)
        end
        assert.are.same({}, H.errors)
    end)

    it("costs nothing per frame", function()
        for _, style in ipairs({ "classic", "timeline" }) do
            local H, d = boot(style)
            usableAll(H)
            publish(H, SET)
            for _ = 1, 3 do
                frame(H, d, 0.2)
            end
            collectgarbage("collect")
            collectgarbage("stop")
            local before = collectgarbage("count")
            for _ = 1, 1000 do
                d.__scripts.OnUpdate(d, 0.01)
            end
            local bytes = (collectgarbage("count") - before) * 1024
            collectgarbage("restart")
            assert.are.equal(0, bytes, style)
        end
    end)

    it("Timeline: timersHidden follows Timers Out of Combat and combat", function()
        local H, d = boot("timeline")
        usableAll(H)
        local tl = H.Hekili.DB.profile.displays.Primary.timeline
        local function all(v, msg)
            for c, b in ipairs(d.Buttons) do
                assert.are.equal(v, b.timersHidden == true, msg .. " cell " .. c)
            end
        end
        tl.oocTimers = false
        publish(H, SET)
        frame(H, d, 0.2)
        all(true, "ooc, option off")
        tl.oocTimers = true
        publish(H, SET)
        frame(H, d, 0.2)
        all(false, "ooc, option on")
        tl.oocTimers = false
        publish(H, SET)
        frame(H, d, 0.2)
        all(true, "ooc, option off again")
        H.Hekili.Engine.Output.status.combat = true
        publish(H, SET)
        frame(H, d, 0.2)
        all(false, "in combat")
        H.Hekili.Engine.Output.status.combat = false
        tl.oocTimers = true
        publish(H, SET)
        frame(H, d, 0.2)
        all(false, "back out of combat, option on")
        H.Hekili.Engine.Output.status.combat = false
        assert.are.same({}, H.errors)
    end)
end)

describe("cooldown spiral opacity", function()
    for _, style in ipairs({ "classic", "timeline" }) do
        it("updates the " .. style .. " and Modern swipes through the display option", function()
            local H, d = boot(style, true)
            local addon = H.Hekili
            addon:EmbedDisplayOptions()
            local option = addon.Options.args.displays.plugins.Primary.Primary.args.main.args.cooldownSwipeAlpha
            local path = { "displays", "Primary", "main", "cooldownSwipeAlpha" }
            assert.is_true(option.isPercent)
            assert.are.equal(0.64, addon:GetDisplayOption(path))

            for _, alpha in ipairs({ option.max, option.min, 0.64 }) do
                addon:SetDisplayOption(path, alpha)
                H.RunTimers(H.ctl.now + 0.5)
                assert.are.equal(alpha, addon:GetDisplayOption(path))
                for i, button in ipairs(d.Buttons) do
                    local cooldown = rawget(button, "Cooldown")
                    if cooldown then
                        assert.are.equal(alpha, rawget(cooldown, "__swipeAlpha"))
                        assert.are.equal(alpha, rawget(d.truthState.ov[i].cd, "__swipeAlpha"))
                    end
                end
            end
            assert.are.equal(0.64, addon.DB.profile.displays.AOE.cooldownSwipeAlpha)
            assert.are.same({}, H.errors)
        end)
    end
end)

describe("the Modern toggle (spec §5.1, §7)", function()
    for _, style in ipairs({ "classic", "timeline" }) do
        it("leaves " .. style .. "'s picks and contract unchanged with the toggle on (R1 parity)", function()
            for _, set in ipairs({ SET, SET_FOCUS, SET_ONE }) do
                local H, d = boot(style)
                usableAll(H)
                publish(H, set)
                frame(H, d, 0.2)
                local want = picks(d)
                local H2, d2 = boot(style, true)
                usableAll(H2)
                publish(H2, set)
                frame(H2, d2, 0.2)
                assert.are.same(want, picks(d2))
                assert.are.equal(H2.ns.UI.Styles[style], d2.style)
                assert.is_true(d2.truthOn)
                assert.are.same({}, H2.errors)
            end
        end)

        it("allocates nothing over 1,000 display frames with the toggle on, on " .. style, function()
            local H, d = boot(style, true)
            usableAll(H)
            publish(H, SET)
            for _ = 1, 3 do
                frame(H, d, 0.2)
            end
            collectgarbage("collect")
            collectgarbage("stop")
            local before = collectgarbage("count")
            for _ = 1, 1000 do
                d.__scripts.OnUpdate(d, 0.01)
            end
            local bytes = (collectgarbage("count") - before) * 1024
            collectgarbage("restart")
            assert.are.same({}, H.errors)
            assert.are.equal(0, bytes)
        end)
    end

    it("defaults off, in its own core field and one Modern tab on every style", function()
        local H = boot("classic")
        local conf = H.Hekili.DB.profile.displays.Primary
        -- AceDB serves defaults through metatables: read each field
        local t = conf.truth
        assert.are.same({ false, true, true, false }, { t.enabled, t.swipes, t.edge, t.confirm })
        assert.is_true(H.ns.UI.StyleNameTaken("truth"))
        assert.is_nil(H.ns.UI.Styles.modern)
        H.Hekili:EmbedDisplayOptions()
        local args = H.Hekili.Options.args.displays.plugins.Primary.Primary.args
        assert.is_table(args.truth)
        assert.is_nil(args.truth.hidden)
        assert.is_nil(args.classic.args.tab_modern)
        local path = { "displays", "Primary", "truth", "enabled" }
        assert.is_false(H.Hekili:GetDisplayOption(path))
        assert.is_true(args.truth.args.swipes.disabled())
        H.Hekili:SetDisplayOption(path, true)
        assert.is_true(conf.truth.enabled)
        assert.is_false(args.truth.args.swipes.disabled())
        for _, k in ipairs({ "swipes", "edge" }) do
            assert.is_true(H.Hekili:GetDisplayOption({ "displays", "Primary", "truth", k }), k)
        end
        assert.is_false(H.Hekili:GetDisplayOption({ "displays", "Primary", "truth", "confirm" }))
        assert.is_nil(args.truth.args.execute)
        assert.is_nil(args.truth.args.ride)
        conf.style = "timeline"
        assert.is_nil(args.truth.hidden) -- core's tab, whatever the style
        assert.are.same({}, H.errors)
    end)

    it("disables the Modern tab's sub-toggles exactly while its toggle is off (on Multi: Primary's)", function()
        local H = boot("classic")
        H.Hekili:EmbedDisplayOptions()
        local plugins = H.Hekili.Options.args.displays.plugins
        local truth = H.Hekili.DB.profile.displays.Primary.truth
        for _, on in ipairs({ false, true, false }) do
            truth.enabled = on
            for _, args in ipairs({ plugins.Primary.Primary.args, plugins.Multi.Multi.args }) do
                assert.is_nil(args.truth.args.enabled.disabled)
                for _, k in ipairs({ "swipes", "edge", "confirm" }) do
                    assert.are.equal(not on, args.truth.args[k].disabled(), k)
                end
            end
        end
        assert.are.same({}, H.errors)
    end)

    it("registers its events only while on, again after a Clear on the next draw, across a style switch", function()
        local H, d = boot("classic", true)
        local function registered()
            local n = 0
            for _, e in ipairs(H.ns.UI.Truth.EVENTS) do
                n = n + (d:IsEventRegistered(e) and 1 or 0)
            end
            return n
        end
        assert.are.equal(3, registered())
        d.style.Clear(d) -- what core's unsubscribe does, then Truth's
        H.ns.UI.Truth.Clear(d)
        assert.are.equal(0, registered())
        publish(H, SET)
        frame(H, d, 0.2)
        assert.are.equal(3, registered())
        H.Hekili:SetDisplayOption({ "displays", "Primary", "main", "style" }, "timeline")
        H.Hekili:BuildUI()
        assert.are.equal(3, registered())
        assert.are.equal(d.styleFrames.timeline.cells, d.truthState.buttons)
        H.Hekili:SetDisplayOption({ "displays", "Primary", "truth", "enabled" }, false)
        H.Hekili:BuildUI()
        assert.are.equal(0, registered())
        assert.is_false(d.truthOn)
        assert.are.same({}, H.errors)
    end)

    it("runs nothing with the toggle off", function()
        local H, d = boot("classic")
        local T, calls = H.ns.UI.Truth, 0
        for _, k in ipairs({ "Build", "Tick", "Draw", "OnGameEvent", "Clear" }) do
            local f = T[k]
            T[k] = function(...)
                calls = calls + 1
                return f(...)
            end
        end
        H.Hekili:BuildUI()
        usableAll(H)
        publish(H, SET)
        frame(H, d, 0.2)
        H.Fire("SPELL_ACTIVATION_OVERLAY_GLOW_SHOW", 1)
        d.style.Clear(d)
        assert.are.equal(0, calls)
        assert.is_false(d.truthOn)
        assert.are.same({}, H.errors)
    end)

    it("paints nothing on a style without the button contract", function()
        local H = boot("classic")
        assert.is_true(H.Hekili:RegisterDisplayStyle("bare", {
            api = H.Hekili.DisplayStyleAPI,
            label = "Bare",
            Build = function(d)
                local b = rawget(d, "bareButton") or H.env.CreateFrame("Button", nil, d)
                rawset(d, "bareButton", b)
                return { b }
            end,
            Draw = function() end,
            Tick = function() end,
            OnGameEvent = function() end,
            Clear = function() end,
            Perimeter = function() end,
            UpdateKeybindings = function() end,
            Options = function()
                return nil
            end,
        }))
        local conf = H.Hekili.DB.profile.displays.Primary
        conf.style, conf.truth.enabled = "bare", true
        H.Hekili:BuildUI()
        local d = rawget(H.env, "HekiliDisplayPrimary")
        local A = ids(H)
        usableAll(H)
        H.ctl.cooldown[A.mortal_strike] = { isActive = true, isOnGCD = false }
        durations[A.mortal_strike] = fake.SECRET
        publish(H, SET)
        frame(H, d, 0.2)
        H.Fire("SPELL_UPDATE_COOLDOWN")
        H.Fire("SPELL_UPDATE_USABLE")
        assert.is_true(d.truthOn)
        assert.are.equal(0, d.truthState.ov[1].spell)
        assert.is_nil(d.truthState.ov[1].cd)
        assert.are.equal(0, fx.n)
        assert.are.same({}, H.errors)
    end)

    it("keeps every probe-gated overlay off in code (M1)", function()
        local H = boot("classic", true)
        assert.are.same({ strip = false, execute = false, ride = false, cdm = false }, H.ns.UI.Truth.VERIFIED)
    end)
end)

describe("Modern's real cooldown swipe (R2, §3.4)", function()
    it("shows the game's cooldown while it runs and hands the style its own swipe back when it ends", function()
        local H, d = boot("classic", true)
        local A = ids(H)
        usableAll(H)
        H.ctl.cooldown[A.mortal_strike] = ACTIVE
        H.ctl.cooldown[A.overpower] = ON_GCD
        durations[A.mortal_strike], durations[A.overpower] = fake.SECRET, fake.SECRET
        publish(H, SET)
        frame(H, d, 0.2)
        local ov, b = d.truthState.ov, d.Buttons
        assert.is_true(ov[1].real)
        assert.is_true(rawequal(fake.SECRET, ov[1].cd.__dur))
        assert.is_true(ov[1].cd.__shown)
        assert.is_false(b[1].Cooldown.__shown)
        assert.is_false(fx.ignore[A.mortal_strike]) -- the press icon's swipe includes the GCD
        assert.is_false(ov[2].real) -- the GCD alone: the style's swipe
        assert.is_nil(fx.ignore[A.overpower])
        H.ctl.cooldown[A.mortal_strike] = nil
        H.Fire("SPELL_UPDATE_COOLDOWN")
        assert.is_false(ov[1].real)
        assert.is_false(ov[1].cd.__shown)
        assert.is_true(b[1].Cooldown.__shown)
        -- R2: the style's own delay look (classic's extend) still runs to Hekili's time
        local exact = H.Hekili.Engine.Output.Primary.recs[1].exact_time
        assert.is_true(math.abs(b[1].Cooldown.__cdStart + b[1].Cooldown.__cdDuration - exact) < 1e-6)
        assert.are.same({}, H.errors)
    end)

    it("fetches a queued icon's cooldown without the GCD; ends on the widget's own OnCooldownDone", function()
        local H, d = boot("classic", true)
        local A = ids(H)
        usableAll(H)
        H.ctl.cooldown[A.overpower] = ACTIVE
        durations[A.overpower] = fake.SECRET
        publish(H, SET)
        frame(H, d, 0.2)
        local ov = d.truthState.ov[2]
        assert.is_true(fx.ignore[A.overpower])
        assert.is_true(ov.real)
        ov.cd.__scripts.OnCooldownDone(ov.cd)
        assert.is_false(ov.real)
        assert.is_true(d.Buttons[2].Cooldown.__shown)
        assert.are.same({}, H.errors)
    end)

    it("fetches only on a spell change and the cooldown events, never per frame", function()
        local H, d = boot("classic", true)
        local A = ids(H)
        usableAll(H)
        H.ctl.cooldown[A.mortal_strike], H.ctl.cooldown[A.overpower] = ACTIVE, ACTIVE
        durations[A.mortal_strike], durations[A.overpower] = fake.SECRET, fake.SECRET
        publish(H, SET)
        frame(H, d, 0.2)
        assert.are.equal(2, fx.n)
        for _ = 1, 50 do
            frame(H, d, 0.01)
        end
        assert.are.equal(2, fx.n)
        publish(H, SET) -- the same spells in the same slots
        frame(H, d, 0.01)
        assert.are.equal(2, fx.n)
        H.Fire("SPELL_UPDATE_COOLDOWN")
        assert.are.equal(4, fx.n)
        H.Fire("SPELL_UPDATE_CHARGES")
        assert.are.equal(6, fx.n)
        publish(H, { { "overpower", 1.0 }, { "mortal_strike", 1.5 } }) -- both slots change spell
        frame(H, d, 0.01)
        assert.are.equal(8, fx.n)
        assert.is_false(fx.ignore[A.overpower]) -- now the press icon
        assert.is_true(fx.ignore[A.mortal_strike])
        assert.are.same({}, H.errors)
    end)

    it("never fetches for an item or a charge spell, and not with swipes off", function()
        local H, d = boot("classic", true)
        local A = ids(H)
        usableAll(H)
        H.ctl.cooldown[A.mortal_strike], H.ctl.cooldown[A.overpower] = ACTIVE, ACTIVE
        durations[A.mortal_strike], durations[A.overpower] = fake.SECRET, fake.SECRET
        rawset(H.Hekili.Engine.Registry.Abilities().overpower, "charges", 2)
        local s = H.ns.Output.Begin("Primary")
        s[1].actionName, s[1].actionID, s[1].item = "mortal_strike", A.mortal_strike, 1234 -- an item record
        s[1].texture, s[1].time, s[1].exact_time = "t1", 1, H.ctl.now + 1
        s[2].actionName, s[2].actionID = "overpower", A.overpower
        s[2].texture, s[2].time, s[2].exact_time = "t2", 1.5, H.ctl.now + 1.5
        H.ns.Output.Publish("Primary", 2)
        frame(H, d, 0.2)
        assert.are.equal(0, fx.n)
        H.Hekili.DB.profile.displays.Primary.truth.swipes = false
        H.Hekili:BuildUI()
        publish(H, SET)
        frame(H, d, 0.2)
        H.Fire("SPELL_UPDATE_COOLDOWN")
        assert.are.equal(0, fx.n)
        assert.are.same({}, H.errors)
    end)

    it("shows the real swipe again on the first publish after a Clear", function()
        local H, d = boot("timeline", true)
        local A = ids(H)
        usableAll(H)
        H.Hekili.DB.profile.displays.Primary.timeline.oocTimers = true -- RM1: Timeline's timers show out of combat
        H.ctl.cooldown[A.mortal_strike] = ACTIVE
        durations[A.mortal_strike] = fake.SECRET
        publish(H, SET)
        frame(H, d, 0.2)
        local T = d.styleFrames.timeline
        local c = T.press
        local ov = d.truthState.ov[c]
        assert.is_true(ov.real)
        d.style.Clear(d) -- what core's unsubscribe does, then Truth's
        H.ns.UI.Truth.Clear(d)
        assert.is_false(ov.cd.__shown)
        publish(H, SET)
        frame(H, d, 0.2)
        assert.is_true(ov.real)
        assert.is_true(ov.cd.__shown)
        assert.is_false(T.cells[c].Cooldown.__shown)
        assert.is_nil(d.truthState.ov[3].cd) -- a lane cell has no swipe
        assert.are.same({}, H.errors)
    end)

    it("keeps the display-only reads in Truth and passes the duration object only to the swipe", function()
        local reads = {}
        for l in io.lines("src/Hekili/UI/Truth.lua") do
            local code = l:gsub("%-%-.*$", "")
            if code:find("Display%.") or code:find("Facade%.Display") then
                reads[#reads + 1] = code:match("^%s*(.-)%s*$")
            end
        end
        assert.are.equal(4, #reads)
        assert.is_truthy(reads[1]:match("^local Display = ns%.Facade%.Display$"), reads[1])
        assert.is_truthy(reads[2]:match("^ov%.dur = Display%.C_Spell%.GetSpellCooldownDuration%(.*%)$"), reads[2])
        assert.are.equal("local curve = Display.C_CurveUtil.CreateCurve()", reads[3])
        assert.are.equal("local ok, alpha = pcall( Display.UnitHealthPercent, unit, false, curve )", reads[4])
        local H, d = boot("classic", true)
        local A = ids(H)
        usableAll(H)
        for _, id in pairs(A) do
            H.ctl.cooldown[id], durations[id] = ACTIVE, fake.SECRET -- raises on compare, arithmetic, concat, index
        end
        publish(H, SET)
        for _ = 1, 5 do
            frame(H, d, 0.2)
            H.Fire("SPELL_UPDATE_COOLDOWN")
            H.Fire("SPELL_UPDATE_USABLE")
        end
        assert.are.same({}, H.errors)
    end)

    it("draws exactly one health band over Classic Primary and forwards the protected alpha", function()
        local H, d = boot("classic")
        local api = H.ns.Facade.Display
        local health = mockHealthCurves(H)

        local shieldWall, potion = { texture = 132362, percent = 25 }, { texture = 134831, percent = 40 }
        publish(H, SET, { shieldWall, potion })
        frame(H, d, 0.2)
        local cue = assert(d.healthCue)
        local first, second = cue.layers[1], cue.layers[2]
        assert.are.equal(d.Buttons[1], cue.button)
        assert.are.equal(132362, first.texture)
        assert.are.equal(134831, second.texture)
        assert.is_true(cue:IsEventRegistered("UNIT_HEALTH"))
        assert.are.equal("tex1", d.Buttons[1].Texture.__tex)
        instrument(cue)
        instrument(first)
        instrument(second)

        for _, band in ipairs({ { 0.45, 0, 0 }, { 0.4, 0, 1 }, { 0.251, 0, 1 }, { 0.25, 1, 0 }, { 0.1, 1, 0 } }) do
            health.player = band[1]
            H.Fire("UNIT_HEALTH", "player")
            assert.are.same({ band[2], band[3] }, { first.__alpha, second.__alpha })
        end
        health.player = 1
        H.Fire("UNIT_HEALTH", "player")
        assert.are.same({ 0, 0, "tex1" }, { first.__alpha, second.__alpha, d.Buttons[1].Texture.__tex })
        health.player = fake.SECRET
        H.Fire("UNIT_HEALTH", "player")
        assert.is_true(rawequal(fake.SECRET, first.__alpha))
        assert.is_true(rawequal(fake.SECRET, second.__alpha))

        -- Both units can qualify at once. The player band above the finisher keeps higher visual priority.
        local drain = { texture = 136163, percent = 25, unit = "target" }
        first.SetFrameLevel = function(self, level)
            self.__level = level
        end
        second.SetFrameLevel = first.SetFrameLevel
        health.player, health.target = 0.2, fake.SECRET
        publish(H, SET, { shieldWall, drain, potion })
        frame(H, d, 0.2)
        assert.is_true(first.__level > second.__level)
        assert.are.equal(1, first.__alpha)
        assert.is_true(rawequal(fake.SECRET, second.__alpha))
        health.player, health.target = 0.9, 0.1
        H.Fire("UNIT_HEALTH", "player")
        H.Fire("UNIT_HEALTH", "target")
        assert.are.same({ 0, 1 }, { first.__alpha, second.__alpha })

        health.target = 0
        H.Fire("UNIT_HEALTH", "target")
        assert.are.equal(0, second.__alpha)
        health.target = 0.1
        H.Fire("PLAYER_TARGET_CHANGED")
        H.Fire("UNIT_HEALTH", "target")
        frame(H, d, 0.3)
        assert.are.equal(0, second.__alpha)
        publish(H, SET, { shieldWall, drain, potion })
        frame(H, d, 0.3)
        assert.are.equal(1, second.__alpha)

        health.player = 0.2
        publish(H, SET, { potion })
        frame(H, d, 0.2)
        assert.are.equal(134831, first.texture)
        assert.are.equal(1, first.__alpha)
        assert.is_false(second.__shown)
        api.UnitHealthPercent = function()
            error("restricted health read")
        end
        H.Fire("UNIT_HEALTH", "player")
        assert.are.equal(0, first.__alpha)

        publish(H, SET)
        frame(H, d, 0.2)
        assert.is_false(cue:IsEventRegistered("UNIT_HEALTH"))
        assert.is_false(cue.__shown)
        assert.are.equal("tex1", d.Buttons[1].Texture.__tex)
        assert.are.same({}, H.errors)
    end)

    it("applies a player-health reserve between pulls and removes it for a combat pet rescue", function()
        local H, d = boot("classic")
        local health = mockHealthCurves(H)
        local funnel = { action = "health_funnel", unit = "pet", percent = 55, playerFloor = 80, texture = 136168 }
        local fallback = { action = "mend_pet", unit = "pet", percent = 65, texture = 132179 }
        local function draw()
            publish(H, SET, { funnel, fallback })
            frame(H, d, 0.2)
        end
        draw()
        local first, second = unpack(d.healthCue.layers)
        local gate = first:GetParent()
        assert.are_not.equal(d.healthCue, gate)
        instrument(first)
        instrument(second)
        instrument(gate)
        for _, case in ipairs({
            { 0.55, 0.80, 1, 1, 1 },
            { 0.55, 0.799, 1, 0, 1 },
            { 0.551, 1, 0, 1, 1 },
            { 0, 1, 0, 1, 0 },
        }) do
            health.pet, health.player = case[1], case[2]
            H.Fire("UNIT_HEALTH", "pet")
            H.Fire("UNIT_HEALTH", "player")
            assert.are.same({ case[3], case[4], case[5] }, { first.__alpha, gate.__alpha, second.__alpha })
        end
        health.pet, health.player = fake.SECRET, fake.SECRET
        H.Fire("UNIT_HEALTH", "pet")
        H.Fire("UNIT_HEALTH", "player")
        assert.is_true(rawequal(fake.SECRET, first.__alpha))
        assert.is_true(rawequal(fake.SECRET, gate.__alpha))

        health.pet, health.player = 0.25, 0.85
        H.Fire("UNIT_PET", "player")
        H.Fire("UNIT_HEALTH", "pet")
        assert.are.equal(0, first.__alpha)
        draw()
        assert.are.equal(1, first.__alpha)
        H.Fire("UNIT_MAXHEALTH", "player")
        H.Fire("UNIT_HEALTH", "pet")
        assert.are.equal(0, first.__alpha)
        funnel.playerFloor = 85.5
        draw()
        assert.are.equal(0, gate.__alpha)
        health.player = 0.855
        H.Fire("UNIT_HEALTH", "player")
        assert.are.equal(1, gate.__alpha)
        for _, unit in ipairs({ "target", "pet" }) do
            H.Fire("UNIT_TARGET", unit)
            H.Fire("UNIT_HEALTH", "pet")
            assert.are.equal(0, first.__alpha)
            draw()
            assert.are.equal(1, first.__alpha)
        end
        health.player = 0.50
        H.Fire("UNIT_HEALTH", "player")
        assert.are.equal(0, gate.__alpha)
        H.Fire("PLAYER_TARGET_CHANGED")
        assert.are.equal(0, first.__alpha)
        funnel.percent, funnel.playerFloor = 30, nil
        health.pet, health.player = 0.30, 0.10
        draw()
        assert.is_nil(first.playerFloor)
        assert.are.equal(1, gate.__alpha)
        assert.are.equal(1, first.__alpha)
        health.pet = 0.301
        H.Fire("UNIT_HEALTH", "pet")
        assert.are.equal(0, first.__alpha)
        assert.are.same({}, H.errors)
    end)

    it("keeps Life Tap above its cost floor and leaves lower health available to later cues", function()
        local H, d = boot("classic")
        local health = mockHealthCurves(H)
        local funnel = { action = "health_funnel", unit = "pet", percent = 30, texture = 136168 }
        local tap = { action = "life_tap", percent = 100, playerFloor = 60, texture = 136126 }
        local drain = { action = "drain_life", percent = 65, texture = 136169 }
        local function draw()
            publish(H, SET, { funnel, tap, drain })
            frame(H, d, 0.2)
        end
        draw()
        local rescue, spend, heal = unpack(d.healthCue.layers)
        local gate = spend:GetParent()
        instrument(rescue)
        instrument(spend)
        instrument(gate)
        instrument(heal)
        health.pet = 0.30
        H.Fire("UNIT_HEALTH", "pet")
        for _, sample in ipairs({
            { 0.599, 0, 1 },
            { 0.60, 1, 1 },
            { 0.65, 1, 1 },
            { 0.651, 1, 0 },
            { 1.0, 1, 0 },
        }) do
            health.player = sample[1]
            H.Fire("UNIT_HEALTH", "player")
            assert.are.same(
                { 1, 1, sample[2], sample[3] },
                { rescue.__alpha, spend.__alpha, gate.__alpha, heal.__alpha }
            )
        end
        assert.is_true(rescue.order > spend.order and spend.order > heal.order)
        health.player = fake.SECRET
        H.Fire("UNIT_HEALTH", "player")
        assert.is_true(rawequal(fake.SECRET, gate.__alpha))
        assert.is_true(rawequal(fake.SECRET, spend.__alpha))
        health.player = 0.70
        H.Fire("UNIT_MAXHEALTH", "player")
        H.Fire("UNIT_HEALTH", "player")
        assert.are.equal(0, spend.__alpha)
        assert.are.equal(1, rescue.__alpha)
        tap.playerFloor = 75
        draw()
        assert.are.same({ 1, 0 }, { spend.__alpha, gate.__alpha })
        health.player = 0.75
        H.Fire("UNIT_HEALTH", "player")
        assert.are.equal(1, gate.__alpha)
        H.Fire("UNIT_STATS", "player")
        H.Fire("UNIT_HEALTH", "player")
        assert.are.equal(0, spend.__alpha)
        assert.are.same({}, H.errors)
    end)

    it("draws Protection emergency layers at the configured health thresholds and falls through on cooldown", function()
        local prot = require("Forever.helpers.protection_leveling")
        local H = prot.warrior(60, 90, {
            health = fake.SECRET,
            classification = "normal",
            talents = { [12975] = 1, [23922] = 1 },
            potion = true,
        })
        H.ctl.itemCount[5512] = 1
        H.ctl.items[5512] = { "Minor Healthstone", icon = 538745 }
        H.Fire("BAG_UPDATE_DELAYED")
        local spec = H.Hekili.State.spec.id
        assert.is_true(H.ns.SetSpecSetting(spec, "last_stand_health", 18))
        assert.is_true(H.ns.SetSpecSetting(spec, "shield_wall_health", 29))
        assert.is_true(H.ns.SetSpecSetting(spec, "healthstone_health", 43))
        assert.is_true(H.ns.SetSpecSetting(spec, "healing_potion_health", 62))
        local health = mockHealthCurves(H)
        H.Hekili.DB.profile.displays.Primary.style = "classic"
        H.Hekili:BuildUI()
        local d = H.env.HekiliDisplayPrimary
        d:UpdateAlpha()
        local out = H.Hekili.Engine.Output.Primary

        local function draw(actions, cutoffs)
            prot.read(H, 0.2)
            frame(H, d, 0.2)
            assert.are.equal(#actions, out.healthCues.n)
            for i, action in ipairs(actions) do
                assert.are.equal(action, out.healthCues[i].action)
                assert.are.equal(cutoffs[i], out.healthCues[i].percent)
                instrument(d.healthCue.layers[i])
            end
        end
        local function visibleAt(value, action)
            health.player = value
            H.Fire("UNIT_HEALTH", "player")
            for i = 1, d.healthCue.count do
                local expected = out.healthCues[i].action == action and 1 or 0
                assert.are.equal(expected, d.healthCue.layers[i].__alpha, out.healthCues[i].action)
            end
        end
        draw({ "last_stand", "shield_wall", "healthstone", "healing_potion" }, { 18, 29, 43, 62 })
        visibleAt(0.18, "last_stand")
        visibleAt(1)
        visibleAt(0.29, "shield_wall")
        visibleAt(0.43, "healthstone")
        visibleAt(0.62, "healing_potion")
        visibleAt(0.621)

        H.ctl.cooldown[12975] = { isActive = true, isOnGCD = false }
        H.Fire("SPELL_UPDATE_COOLDOWN")
        draw({ "shield_wall", "healthstone", "healing_potion" }, { 29, 43, 62 })
        visibleAt(0.18, "shield_wall")
        visibleAt(1)
    end)

    for _, style in ipairs({ "classic", "timeline" }) do
        it("keeps Guardian emergencies off the full-health main icon with a held low band in " .. style, function()
            local _, out, H = require("Forever.helpers.feral_pve").tank({
                level = 60,
                combat = true,
                rage = 30,
                health = fake.SECRET,
                known = { 5487, 6807, 22842, 22812 },
                setup = function(h, ctl)
                    ctl.items[5512], ctl.itemCount[5512] = { "Minor Healthstone", icon = 538745 }, 1
                    ctl.items[118], ctl.itemCount[118] = { "Minor Healing Potion", icon = 134829 }, 1
                    h.Fire("BAG_UPDATE_DELAYED")
                    local facade, belief = h.ns.Facade, h.ns.VirtualState
                    local known, previous = facade.Known, belief.Health
                    local held = { lo = 0.09, hi = 0.10, est = 0.095, conf = 1, basis = "observed" }
                    belief.Health = function(unit, now)
                        if unit == "player" then
                            return held
                        end
                        return previous(unit, now)
                    end
                    facade.Known = function(kind, ...)
                        return kind == facade.KNOWN_HEALTH or known(kind, ...)
                    end
                end,
            })
            local spec = H.Hekili.State.spec.id
            assert.is_true(H.ns.SetSpecSetting(spec, "frenzied_regeneration_health", 18))
            assert.is_true(H.ns.SetSpecSetting(spec, "healthstone_health", 32))
            assert.is_true(H.ns.SetSpecSetting(spec, "healing_potion_health", 45))
            assert.is_true(H.ns.SetSpecSetting(spec, "barkskin_health", 63))
            local health = mockHealthCurves(H)
            H.Hekili.DB.profile.displays.Primary.style = style
            H.Hekili:BuildUI()
            local d = H.env.HekiliDisplayPrimary
            d:UpdateAlpha()
            assert(headless.cycle(H, H.ctl.now + 0.2))
            frame(H, d, 0.2)
            local actions = { "frenzied_regeneration", "healthstone", "healing_potion", "barkskin" }
            assert.is_true(out.count > 0)
            assert.are.equal(#actions, out.healthCues.n)
            for i, action in ipairs(actions) do
                assert.are.equal(action, out.healthCues[i].action)
                assert.are_not.equal(action, out.recs[1].actionName)
                instrument(d.healthCue.layers[i])
            end
            for _, sample in ipairs({
                { 1 },
                { 0.18, actions[1] },
                { 0.32, actions[2] },
                { 0.45, actions[3] },
                { 0.63, actions[4] },
                { 1 },
            }) do
                health.player = sample[1]
                H.Fire("UNIT_HEALTH", "player")
                for i, action in ipairs(actions) do
                    assert.are.equal(action == sample[2] and 1 or 0, d.healthCue.layers[i].__alpha, action)
                end
            end
            assert.are.same({}, H.errors)
        end)
    end

    it("shows Fury's healthstone or Reckless Swings on the correct side of 30 percent", function()
        local fixture = require("Forever.helpers.protection_leveling")
        local H = fixture.warrior(42, 40, {
            pack = "Fury (wowsims.com)",
            form = 3,
            health = fake.SECRET,
            classification = "normal",
            targetVictim = "party1",
            talents = { [1329555] = 1 },
        })
        H.ctl.itemCount[5512] = 1
        H.ctl.items[5512] = { "Minor Healthstone", icon = 538745 }
        H.Fire("BAG_UPDATE_DELAYED")
        local health = mockHealthCurves(H)
        H.Hekili.DB.profile.displays.Primary.style = "classic"
        H.Hekili:BuildUI()
        local display = H.env.HekiliDisplayPrimary
        display:UpdateAlpha()
        local out = H.Hekili.Engine.Output.Primary
        local function draw()
            fixture.read(H, 0.2)
            frame(H, display, 0.2)
            assert.are.equal("whirlwind", out.recs[1].actionName)
        end
        draw()
        assert.are.equal(2, out.healthCues.n)
        assert.are.equal("healthstone", out.healthCues[1].action)
        assert.are.equal("reckless_swings", out.healthCues[2].action)
        local heal, swings = unpack(display.healthCue.layers)
        local floor = swings:GetParent()
        instrument(heal)
        instrument(swings)
        instrument(floor)
        for _, sample in ipairs({ { 1, 0, 1 }, { 0.301, 0, 1 }, { 0.30, 1, 0 }, { 0.29, 1, 0 } }) do
            health.player = sample[1]
            H.Fire("UNIT_HEALTH", "player")
            assert.are.same({ sample[2], sample[3] }, { heal.__alpha, swings.__alpha * floor.__alpha })
        end
        H.Hekili.Engine.settings.specs[H.Hekili.State.spec.id].abilities.reckless_swings.disabled = true
        draw()
        assert.are.equal(1, out.healthCues.n)
        assert.are.equal("healthstone", out.healthCues[1].action)
        health.player = 1
        H.Fire("UNIT_HEALTH", "player")
        assert.are.equal(0, heal.__alpha)
        H.Hekili:FireToggle("defensives", "off")
        draw()
        assert.are.equal(0, out.healthCues.n)
    end)

    it("shows the health cue's own binding and global cooldown over a different primary action", function()
        local H, d = boot("classic")
        local api = H.ns.Facade.Display
        H.env.Enum.LuaCurveType = { Step = 1 }
        api.C_CurveUtil.CreateCurve = function()
            return { SetType = function() end, AddPoint = function() end }
        end
        api.UnitHealthPercent = function()
            return fake.SECRET
        end
        local function recordText(self, value)
            self.__text = value
        end
        local conf = H.Hekili.DB.profile.displays.Primary
        local choice = { action = "drain_soul", texture = 136163, percent = 25, unit = "target" }
        H.Hekili.GetBindingForAction = function(_, action, display, slot)
            assert.are.equal(conf, display)
            assert.are.equal(1, slot)
            assert.are.equal("drain_soul", action)
            return "5"
        end
        local function draw()
            publish(H, SET, { choice })
            frame(H, d, 0.1)
        end
        choice.gcdStart, choice.gcdDuration = H.ctl.now, 1.5
        draw()
        local layer = assert(d.healthCue.layers[1])
        assert.are.equal(layer, layer.swipe:GetParent())
        assert.are.equal(layer, layer.Keybinding:GetParent())
        instrument(layer.swipe)
        layer.Keybinding.SetText, d.Buttons[1].Keybinding.SetText = recordText, recordText
        choice.gcdStart = H.ctl.now
        draw()
        assert.are.same(
            { choice.gcdStart, 1.5, true },
            { layer.swipe.__cdStart, layer.swipe.__cdDuration, layer.swipe:IsShown() }
        )
        assert.are.equal("5", layer.Keybinding.__text)
        assert.are.equal("K1", d.Buttons[1].Keybinding.__text)
        choice.gcdStart, choice.gcdDuration = nil, nil
        draw()
        assert.is_false(layer.swipe:IsShown())
        assert.are.equal("5", layer.Keybinding.__text)
        conf.classic.keybindings.enabled = false
        draw()
        assert.is_nil(layer.Keybinding.__text)
        assert.are.same({}, H.errors)
    end)

    it("shows a cue-only Classic Defensives publish and clears it on blank, disable or style change", function()
        local H, d = boot("classic", false, "Defensives")
        local api = H.ns.Facade.Display
        H.env.Enum.LuaCurveType = { Step = 1 }
        api.C_CurveUtil.CreateCurve = function()
            return { SetType = function() end, AddPoint = function() end }
        end
        api.UnitHealthPercent = function()
            return fake.SECRET
        end
        local choices = { { texture = 134831, percent = 40 } }
        local function draw(healthCues)
            publish(H, {}, healthCues, "Defensives")
            frame(H, d, 0.3)
        end

        draw(choices)
        local cue = assert(d.healthCue)
        instrument(cue)
        instrument(cue.layers[1])
        assert.are.equal(d, cue:GetParent())
        assert.are.equal(d.Buttons[1], cue.button)
        assert.is_false(d.Buttons[1]:IsShown())
        assert.are.equal(134831, cue.layers[1].texture)
        H.Fire("UNIT_HEALTH", "player")
        assert.is_true(rawequal(fake.SECRET, cue.layers[1].__alpha))
        assert.are.equal(0, H.ns.Output.Defensives.count)
        assert.are.equal(0, H.ns.Output.Primary.healthCues.n)

        draw()
        assert.is_false(cue:IsEventRegistered("UNIT_HEALTH"))
        assert.is_false(cue:IsShown())
        draw(choices)
        assert.is_true(cue:IsShown())
        H.Hekili:FireToggle("defensives", "off")
        assert.is_false(cue:IsShown())
        assert.is_false(cue:IsEventRegistered("UNIT_HEALTH"))
        H.Hekili:FireToggle("defensives", "on")
        frame(H, d, 0.3)
        assert.is_false(cue:IsShown())
        draw(choices)
        assert.is_true(cue:IsShown())
        H.Hekili.DB.profile.displays.Defensives.style = "timeline"
        H.Hekili:BuildUI()
        draw(choices)
        assert.is_false(cue:IsShown())
        assert.is_false(cue:IsEventRegistered("UNIT_HEALTH"))
        assert.are.same({}, H.errors)
    end)
    it(
        "hides the real swipe while the style hides its own timers, and brings it back when they return (RM1)",
        function()
            local H, d = boot("timeline", true)
            local A = ids(H)
            usableAll(H)
            local tl = H.Hekili.DB.profile.displays.Primary.timeline
            tl.oocTimers = false -- out of combat: Timeline hides its sweeps
            H.ctl.cooldown[A.mortal_strike] = ACTIVE
            durations[A.mortal_strike] = fake.SECRET
            publish(H, SET)
            frame(H, d, 0.2)
            local T = d.styleFrames.timeline
            local c = T.press
            local ov, b = d.truthState.ov[c], T.cells[c]
            assert.is_true(b.timersHidden)
            assert.is_true(ov.real)
            assert.is_falsy(ov.cd.__shown)
            tl.oocTimers = true
            publish(H, SET)
            frame(H, d, 0.2)
            assert.is_false(b.timersHidden)
            assert.is_true(ov.cd.__shown)
            assert.is_false(b.Cooldown.__shown)
            tl.oocTimers = false
            publish(H, SET)
            frame(H, d, 0.2)
            assert.is_true(b.timersHidden)
            assert.is_false(ov.cd.__shown)
            assert.is_true(b.Cooldown.__shown)
            H.Fire("SPELL_UPDATE_COOLDOWN") -- a refetch while hidden keeps it hidden
            assert.is_true(ov.real)
            assert.is_false(ov.cd.__shown)
            assert.are.same({}, H.errors)
        end
    )

    for _, style in ipairs({ "classic", "timeline" }) do
        it(
            "keeps " .. style .. "'s own surfaces with a real swipe running; only its Cooldown swaps (R1, R2)",
            function()
                local function run(on)
                    local H, d = boot(style, on)
                    local A = ids(H)
                    usableAll(H)
                    H.Hekili.DB.profile.displays.Primary.timeline.oocTimers = true
                    H.ctl.cooldown[A.mortal_strike] = ACTIVE
                    durations[A.mortal_strike] = fake.SECRET
                    publish(H, SET)
                    frame(H, d, 0.2)
                    frame(H, d, 0.2)
                    assert.are.same({}, H.errors)
                    return d
                end
                local off, on = run(false), run(true)
                assert.are.same(picks(off), picks(on))
                local swaps = 0
                for c, b in ipairs(on.Buttons) do
                    local cd, ov = rawget(b, "Cooldown"), on.truthState.ov[c]
                    if ov.cdShown then
                        swaps = swaps + 1
                        assert.are.equal(1, b.recIndex, "button " .. c)
                        assert.is_true(ov.cd.__shown, "button " .. c)
                        assert.is_false(cd.__shown, "button " .. c)
                    elseif cd then
                        assert.are.equal(rawget(off.Buttons[c].Cooldown, "__shown"), cd.__shown, "button " .. c)
                    end
                end
                assert.are.equal(1, swaps)
            end
        )
    end

    it("leaves the style's swipe in charge when the widget ends inside SetCooldownFromDurationObject", function()
        local H, d = boot("classic", true)
        local A = ids(H)
        usableAll(H)
        local ov = d.truthState.ov[1]
        rawset(ov.cd, "SetCooldownFromDurationObject", function(self, dur) -- an already-expired duration object
            rawset(self, "__dur", dur)
            self.__scripts.OnCooldownDone(self)
        end)
        H.ctl.cooldown[A.mortal_strike] = ACTIVE
        durations[A.mortal_strike] = fake.SECRET
        publish(H, SET)
        frame(H, d, 0.2)
        assert.is_true(rawequal(fake.SECRET, ov.cd.__dur))
        assert.is_false(ov.real)
        assert.is_false(ov.cdShown)
        assert.is_false(ov.cd.__shown)
        assert.is_true(d.Buttons[1].Cooldown.__shown)
        assert.are.same({}, H.errors)
    end)

    it("hands back to the style's look when the duration ends early while isActive is still set", function()
        local H, d = boot("classic", true)
        local A = ids(H)
        usableAll(H)
        H.ctl.cooldown[A.mortal_strike] = ACTIVE
        durations[A.mortal_strike] = fake.SECRET
        publish(H, SET)
        frame(H, d, 0.2)
        local ov, b = d.truthState.ov[1], d.Buttons[1]
        assert.is_true(ov.cd.__shown)
        ov.cd.__scripts.OnCooldownDone(ov.cd) -- the plain flag still says active
        for _ = 1, 5 do
            frame(H, d, 0.2)
        end
        assert.is_false(ov.real)
        assert.is_false(ov.cd.__shown)
        assert.is_true(b.Cooldown.__shown)
        local exact = H.Hekili.Engine.Output.Primary.recs[1].exact_time
        assert.is_true(math.abs(b.Cooldown.__cdStart + b.Cooldown.__cdDuration - exact) < 1e-6)
        assert.are.same({}, H.errors)
    end)

    it("fetches for a default charges = 1 ability and skips a function-valued charges", function()
        local H, d = boot("classic", true)
        local A = ids(H)
        usableAll(H)
        local abilities = H.Hekili.Engine.Registry.Abilities()
        assert.are.equal(1, rawget(abilities.mortal_strike, "charges"))
        rawset(abilities.overpower, "charges", nil)
        abilities.overpower.funcs.charges = function()
            return 2
        end
        H.ctl.cooldown[A.mortal_strike], H.ctl.cooldown[A.overpower] = ACTIVE, ACTIVE
        durations[A.mortal_strike], durations[A.overpower] = fake.SECRET, fake.SECRET
        publish(H, SET)
        frame(H, d, 0.2)
        assert.are.equal(1, fx.n)
        assert.is_false(fx.ignore[A.mortal_strike])
        assert.is_nil(fx.ignore[A.overpower])
        assert.is_true(d.truthState.ov[1].real)
        assert.is_true(d.truthState.ov[2].charged)
        assert.is_false(d.truthState.ov[2].real)
        assert.are.same({}, H.errors)
    end)

    it("clears on core's own paths: an unsubscribe (alpha 0) and Deactivate", function()
        for _, path in ipairs({ "unsubscribe", "deactivate" }) do
            local H, d = boot("classic", true)
            local A = ids(H)
            usableAll(H)
            H.ctl.cooldown[A.mortal_strike] = ACTIVE
            durations[A.mortal_strike] = fake.SECRET
            publish(H, SET)
            frame(H, d, 0.2)
            local ov = d.truthState.ov[1]
            assert.is_true(ov.cd.__shown, path)
            if path == "unsubscribe" then
                d.Active = false
                d:UpdateAlpha()
            else
                d:Deactivate()
            end
            assert.is_false(ov.cd.__shown, path)
            assert.is_false(ov.real, path)
            assert.is_true(d.Buttons[1].Cooldown.__shown, path)
            for _, e in ipairs(H.ns.UI.Truth.EVENTS) do
                assert.is_false(d:IsEventRegistered(e), path .. " " .. e)
            end
            assert.are.same({}, H.errors)
        end
    end)
end)

describe("Modern's usability edge (§3.2)", function()
    local function setup(style)
        local H, d = boot(style or "classic", true)
        usableAll(H)
        publish(H, SET)
        frame(H, d, 0.2)
        return H, d, ids(H), d.truthState.ov[1]
    end

    it("dims at once on SPELL_UPDATE_USABLE when the game says not usable, between pulses", function()
        local H, d, A, ov = setup()
        assert.is_false(ov.dimShown)
        H.ctl.usable[A.mortal_strike] = { false, true }
        H.Fire("SPELL_UPDATE_USABLE")
        assert.is_true(ov.dimShown)
        assert.is_true(ov.veil.__shown)
        H.ctl.usable[A.mortal_strike] = { false, false } -- an unmet proc or condition dims too (plan ruling 1)
        H.Fire("SPELL_UPDATE_USABLE")
        assert.is_true(ov.dimShown)
        assert.are.same({}, H.errors)
    end)

    it("checks an exact rank on draw and on usability changes when the highest rank costs too much", function()
        local H, d, A, ov = setup()
        local family = H.Hekili.Class.abilities.mortal_strike
        assert.are_not.equal(family.id, A.mortal_strike)
        H.Hekili.Class.abilities.test_rank = setmetatable({ exactRank = true }, { __index = family })
        H.ctl.usable[family.id], H.ctl.usable[A.mortal_strike] = { true, false }, { false, true }
        H.ns.Output.steady = false
        publish(H, { { "test_rank", 0 } })
        frame(H, d, 0.2)
        assert.is_true(ov.usable)
        H.ctl.usable[family.id] = { false, true }
        H.Fire("SPELL_UPDATE_USABLE")
        assert.is_false(ov.usable)
        H.ctl.usable[family.id] = { true, false }
        H.Fire("SPELL_UPDATE_USABLE")
        assert.is_true(ov.usable)
        assert.are.same({}, H.errors)
    end)

    it("undims only after 0.1 s with no publish and no cast of ours", function()
        local H, d, A, ov = setup()
        H.ns.Output.hold = 3
        H.ctl.usable[A.mortal_strike] = { false, true }
        H.Fire("SPELL_UPDATE_USABLE")
        H.ctl.usable[A.mortal_strike] = { true, false }
        H.Fire("SPELL_UPDATE_USABLE")
        assert.is_true(ov.dimShown)
        frame(H, d, 0.05)
        assert.is_true(ov.dimShown)
        frame(H, d, 0.06)
        assert.is_false(ov.dimShown)
        assert.is_false(ov.veil.__shown)
    end)

    it("never blinks: a flip back and forth restarts the wait", function()
        local H, d, A, ov = setup()
        H.ns.Output.hold = 3
        H.ctl.usable[A.mortal_strike] = { false, true }
        H.Fire("SPELL_UPDATE_USABLE")
        H.ctl.usable[A.mortal_strike] = { true, false }
        H.Fire("SPELL_UPDATE_USABLE")
        frame(H, d, 0.05)
        H.ctl.usable[A.mortal_strike] = { false, true }
        H.Fire("SPELL_UPDATE_USABLE")
        H.ctl.usable[A.mortal_strike] = { true, false }
        H.Fire("SPELL_UPDATE_USABLE")
        frame(H, d, 0.06)
        assert.is_true(ov.dimShown)
        frame(H, d, 0.05)
        assert.is_false(ov.dimShown)
    end)

    it("undims after Output.hold publishes, or at the first publish after our own cast", function()
        local H, d, A, ov = setup()
        H.ns.Output.hold = 2
        H.ctl.usable[A.mortal_strike] = { false, true }
        H.Fire("SPELL_UPDATE_USABLE")
        H.ctl.usable[A.mortal_strike] = { true, false }
        H.Fire("SPELL_UPDATE_USABLE")
        publish(H, SET)
        frame(H, d, 0.01)
        assert.is_true(ov.dimShown)
        publish(H, SET)
        frame(H, d, 0.01)
        assert.is_false(ov.dimShown)
        H.ns.Output.hold = 3
        H.ctl.usable[A.mortal_strike] = { false, true }
        H.Fire("SPELL_UPDATE_USABLE")
        H.ctl.usable[A.mortal_strike] = { true, false }
        H.Fire("SPELL_UPDATE_USABLE")
        H.ns.Output.Acted()
        publish(H, SET)
        frame(H, d, 0.01)
        assert.is_false(ov.dimShown)
        assert.are.same({}, H.errors)
    end)

    it("dims a lane icon too, and nothing with the edge off", function()
        local H, d, A = setup("timeline")
        local T = d.styleFrames.timeline
        local lane = 3
        local spell = A[T.cells[lane].Action]
        H.ctl.usable[spell] = { false, true }
        H.Fire("SPELL_UPDATE_USABLE")
        assert.is_true(d.truthState.ov[lane].dimShown)
        H.Hekili.DB.profile.displays.Primary.truth.edge = false
        H.Hekili:BuildUI()
        publish(H, SET)
        frame(H, d, 0.2)
        H.Fire("SPELL_UPDATE_USABLE")
        for c, ov in ipairs(d.truthState.ov) do
            assert.is_false(ov.dimShown, "button " .. c)
        end
        assert.are.same({}, H.errors)
    end)

    it("leaves nothing on a slot whose record went away", function()
        local H, d, A = setup()
        for _, id in pairs(A) do
            H.ctl.usable[id] = { false, true }
        end
        H.Fire("SPELL_UPDATE_USABLE")
        assert.is_true(d.truthState.ov[3].dimShown)
        publish(H, SET_ONE)
        frame(H, d, 0.2)
        for c = 2, #d.Buttons do
            assert.is_false(d.truthState.ov[c].dimShown, "button " .. c)
        end
        H.ns.Output.Begin("Primary")
        H.ns.Output.Publish("Primary", 0)
        frame(H, d, 0.2)
        for c, ov in ipairs(d.truthState.ov) do
            assert.is_false(ov.dimShown, "button " .. c)
            assert.is_false(ov.real or false, "button " .. c)
        end
        assert.are.same({}, H.errors)
    end)
end)
describe("Modern's proc mark (R3, M11)", function()
    it("marks the next icon when the game lights its overlay, never a queued one", function()
        local H, d = boot("classic", true)
        local A = ids(H)
        usableAll(H)
        lit(H, "mortal_strike")
        lit(H, "overpower")
        publish(H, SET)
        frame(H, d, 0.2)
        local ov = d.truthState.ov
        assert.is_true(ov[1].markShown)
        assert.is_false(ov[2].markShown)
        assert.are.same({}, H.errors)
    end)

    it("marks the focus cell and the next box on timeline, never a lane icon", function()
        local H, d = boot("timeline", true)
        local A = ids(H)
        usableAll(H)
        for _, e in ipairs(SET_FOCUS) do
            lit(H, e[1])
        end
        publish(H, SET_FOCUS)
        frame(H, d, 0.2)
        local T, ov = d.styleFrames.timeline, d.truthState.ov
        assert.is_true(T.focused)
        assert.are.equal(3, T.rec[1]) -- the flagged record in the now circle
        assert.are.equal(1, T.rec[T.press])
        assert.is_true(ov[1].markShown)
        assert.is_true(ov[T.press].markShown)
        for c = 3, #ov do
            assert.is_false(ov[c].markShown, "lane cell " .. c)
        end
        assert.are.same({}, H.errors)
    end)

    it("never marks a dimmed icon; the mark comes back with the dim's hold", function()
        local H, d = boot("classic", true)
        local A = ids(H)
        usableAll(H)
        H.ns.Output.hold = 3
        lit(H, "mortal_strike")
        publish(H, SET)
        frame(H, d, 0.2)
        local ov = d.truthState.ov[1]
        assert.is_true(ov.markShown)
        H.ctl.usable[A.mortal_strike] = { false, false }
        H.Fire("SPELL_UPDATE_USABLE")
        assert.is_true(ov.dimShown)
        assert.is_false(ov.markShown)
        H.ctl.usable[A.mortal_strike] = { true, false }
        H.Fire("SPELL_UPDATE_USABLE")
        frame(H, d, 0.05)
        assert.is_false(ov.markShown)
        frame(H, d, 0.06)
        assert.is_false(ov.dimShown)
        assert.is_true(ov.markShown)
        H.Hekili.DB.profile.displays.Primary.truth.confirm = false
        H.Hekili:BuildUI()
        publish(H, SET)
        frame(H, d, 0.2)
        assert.is_false(d.truthState.ov[1].markShown)
        assert.are.same({}, H.errors)
    end)

    it("draws no proc mark with the default settings (confirm off)", function()
        local H, d = boot("classic", true)
        local A = ids(H)
        usableAll(H)
        H.Hekili.DB.profile.displays.Primary.truth.confirm = nil -- back to the default
        H.Hekili:BuildUI()
        publish(H, SET)
        frame(H, d, 0.2)
        assert.is_false(d.truthState.ov[1].markShown)
        assert.are.same({}, H.errors)
    end)

    for _, style in ipairs({ "classic", "timeline" }) do
        it("allocates nothing over 1,000 frames with a real swipe, a dim and a mark showing on " .. style, function()
            local H, d = boot(style, true)
            local A = ids(H)
            usableAll(H)
            H.ctl.cooldown[A.mortal_strike] = ACTIVE
            durations[A.mortal_strike] = fake.SECRET
            lit(H, "mortal_strike")
            H.ctl.usable[A.slam] = { false, true }
            publish(H, SET)
            for _ = 1, 3 do
                frame(H, d, 0.2)
            end
            local ov = d.truthState.ov
            local press = nextButton(d)
            assert.is_true(ov[press].real)
            assert.is_true(ov[press].markShown)
            local dimmed = 0 -- the button drawing slam (record 3): a dim and a mark never share a button
            for c, b in ipairs(d.Buttons) do
                if b.recIndex == 3 then
                    dimmed = c
                end
            end
            assert.are_not.equal(0, dimmed)
            assert.are_not.equal(press, dimmed)
            assert.is_true(ov[dimmed].dimShown)
            assert.is_true(ov[dimmed].veil.__shown)
            collectgarbage("collect")
            collectgarbage("stop")
            local before = collectgarbage("count")
            for _ = 1, 1000 do
                d.__scripts.OnUpdate(d, 0.01)
            end
            local bytes = (collectgarbage("count") - before) * 1024
            collectgarbage("restart")
            assert.are.same({}, H.errors)
            assert.are.equal(0, bytes)
        end)
    end
end)

describe("Modern's usability edge on a press-only change (Task 5 review)", function()
    it("keeps the settle when only the press flag flips: a dim never clears early", function()
        local H, d = boot("timeline", true)
        local A = ids(H)
        usableAll(H)
        H.ns.Output.hold = 3
        publish(H, SET_FOCUS)
        frame(H, d, 0.2)
        local T, ov = d.styleFrames.timeline, d.truthState.ov[1]
        assert.are.equal(3, T.rec[1])
        assert.is_false(ov.press)
        H.ctl.usable[A.overpower] = { false, true }
        H.Fire("SPELL_UPDATE_USABLE")
        assert.is_true(ov.dimShown)
        H.ctl.usable[A.overpower] = { true, false }
        H.Fire("SPELL_UPDATE_USABLE")
        -- the same spell in the now circle, now record 1: the press flag flips, the spell does not
        publish(H, { { "overpower", 0.5, 1 }, { "mortal_strike", 1.0 }, { "slam", 2.0 }, { "rend", 3.0 } })
        frame(H, d, 0.01)
        assert.are.equal(1, T.rec[1])
        assert.is_true(ov.press)
        assert.is_true(ov.dimShown)
        frame(H, d, 0.1)
        assert.is_false(ov.dimShown)
        assert.are.same({}, H.errors)
    end)
end)

describe("Modern's proc mark: only a published spell, settled, keyed apart (Task 6 review)", function()
    it("never marks from a stale resolved slot past the published count", function()
        local H, d = boot("classic", true)
        usableAll(H)
        publish(H, SET_ONE)
        frame(H, d, 0.2)
        local Truth, conf = H.ns.UI.Truth, H.Hekili.DB.profile.displays.Primary
        local out, b, ov = d.truthState.out, d.Buttons[2], d.truthState.ov[2]
        d.resolved[2].glow = true -- left over from an earlier, longer publish (Resolve rewrites 1 .. out.count)
        b.recIndex, b.isFocus = 2, true -- a contract pointing past out.count
        Truth.Draw(d, conf, out)
        for _ = 1, 3 do
            H.ctl.now = H.ctl.now + 0.2
            Truth.Tick(d, conf, out, H.ctl.now)
        end
        assert.is_false(ov.markShown)
        assert.are.same({}, H.errors)
    end)

    it("never marks an item record, even on an overlayed id", function()
        local H, d = boot("classic", true)
        local A = ids(H)
        usableAll(H)
        lit(H, "mortal_strike")
        local s = H.ns.Output.Begin("Primary")
        local r = s[1]
        r.actionName, r.actionID, r.texture, r.keybind =
            "mortal_strike", H.Hekili.Engine.Registry.Abilities().mortal_strike.id, "tex1", "K1"
        r.time, r.exact_time, r.item = 0.5, H.ctl.now + 0.5, 1
        H.ns.Output.Publish("Primary", 1)
        for _ = 1, 3 do
            frame(H, d, 0.2)
        end
        assert.is_true(d.resolved[1].glow) -- the glow is there; the record is not a spell
        assert.is_false(d.truthState.ov[1].markShown)
        assert.are.same({}, H.errors)
    end)

    it("settles a mark a press-only change brings, and drops one it takes away by the next frame", function()
        local H, d = boot("timeline", true)
        local A = ids(H)
        usableAll(H)
        H.ns.Output.hold = 3
        lit(H, "mortal_strike")
        local FOCUS_FIRST = { { "overpower", 0.5, 1 }, { "mortal_strike", 1.0 }, { "slam", 2.0 }, { "rend", 3.0 } }
        local MS_FIRST = { { "mortal_strike", 0.5 }, { "slam", 1.0 }, { "overpower", 2.0, 1 }, { "rend", 3.0 } }
        publish(H, FOCUS_FIRST)
        frame(H, d, 0.2)
        local T, ov = d.styleFrames.timeline, d.truthState.ov[2]
        assert.are.equal(2, T.rec[2]) -- the next box draws mortal strike as record 2: not the press, no mark
        assert.is_false(ov.press)
        assert.is_false(ov.markShown)
        publish(H, MS_FIRST)
        frame(H, d, 0.01)
        assert.are.equal(1, T.rec[2]) -- the same spell, now the press: only the press flag changed
        assert.is_true(ov.press)
        assert.is_false(ov.markShown) -- no blink in: the glow must hold first
        frame(H, d, 0.05)
        assert.is_false(ov.markShown)
        frame(H, d, 0.11)
        assert.is_true(ov.markShown)
        publish(H, FOCUS_FIRST)
        frame(H, d, 0.01)
        frame(H, d, 0.01)
        assert.is_false(ov.markShown) -- less ready shows at once
        assert.are.same({}, H.errors)
    end)

    it("stops only its own keyed glow: the style's glow and Timeline's focus glow stay", function()
        local H, d = boot("timeline", true)
        local A = ids(H)
        usableAll(H)
        local tl = H.Hekili.DB.profile.displays.Primary.timeline
        tl.focusReadyStyle, tl.nowFallback = "glow", "empty"
        tl.glow.enabled, tl.glow.mode = true, "autocast" -- the style's own glow: unkeyed
        lit(H, "overpower")
        publish(H, { { "overpower", 0, 1 }, { "mortal_strike", 1.0 }, { "slam", 2.0 }, { "rend", 3.0 } })
        frame(H, d, 0.2)
        local b, ov = d.Buttons[1], d.truthState.ov[1]
        assert.is_true(ov.markShown)
        assert.truthy(rawget(b, "_AutoCastGlowtruth"))
        assert.truthy(rawget(b, "_AutoCastGlowfocus"))
        assert.is_true(b.glowing)
        local own = rawget(b, "_AutoCastGlow")
        assert.truthy(own)
        assert.is_true(b.readyGlow)
        -- the headless frame pool's Release is a no-op, so the stop calls themselves are what we check
        local Glower, stops = H.env.LibStub("LibCustomGlow-1.0"), {}
        local stop = Glower.AutoCastGlow_Stop
        Glower.AutoCastGlow_Stop = function(r, key)
            stops[#stops + 1] = { r, key }
            return stop(r, key)
        end
        H.ctl.usable[A.overpower] = { false, true }
        H.Fire("SPELL_UPDATE_USABLE")
        Glower.AutoCastGlow_Stop = stop
        assert.is_false(ov.markShown)
        assert.are.same({ { b, "truth" } }, stops)
        assert.are.equal(own, rawget(b, "_AutoCastGlow"))
        assert.is_true(b.glowing)
        assert.is_true(b.readyGlow)
        assert.are.same({}, H.errors)
    end)
end)
