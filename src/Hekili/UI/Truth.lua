local _, ns = ...
-- UI/Truth.lua: the truth layer behind a display's Modern toggle (Modern display spec §5.1-5.2, decision M2). Core
-- attaches it to the bound style's buttons (UI/UI.lua bindStyle) and calls it right after each style member, only
-- while displays[ id ].truth.enabled is on; no style wraps another. It is the only reader of Facade.Display
-- (tools/check_api_reads.sh). It reads the optional button contract (recIndex, isFocus, round, timersHidden, Cooldown;
-- UI/Styles.lua), the published records, d.resolved, plain facade rows and conf.truth; never a style's subtable.
-- Its glow helper use follows Classic's (UI/Styles/Classic.lua): Hekili code by Hekili's authors and maintainers.
-- Phase 1: lifecycle, overlays and events (Task 3), the real cooldown swipe (Task 4), the usability edge (Task 5) and
-- the proc mark (Task 6).
-- Classic health cues on Primary and Defensives share this display-only API boundary and run independently of Modern.

local Facade = ns.Facade
local CreateFrame, C_Spell = Facade.CreateFrame, Facade.C_Spell
local Display = ns.Facade.Display
local Registry = Hekili.Engine.Registry
local Glower = LibStub( "LibCustomGlow-1.0" )

local CIRCLE = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
local WHITE = "Interface\\Buttons\\WHITE8X8"
local VEIL_ALPHA = 0.5
local SETTLE = 0.1 -- spec §3.2: how long a "back to ready" must hold
local MARK, KEY = { 1, 0.8, 0.1, 1 }, "truth" -- Timeline's gold; keyed apart from the style's glow and "focus"

local Truth = {}

-- Overlays gated on an in-game probe stay off in code until the ledger row passes (M1).
Truth.VERIFIED = { strip = false, execute = false, ride = false, cdm = false }

Truth.EVENTS = { "SPELL_UPDATE_COOLDOWN", "SPELL_UPDATE_CHARGES", "SPELL_UPDATE_USABLE" }

local function register( d )
    for _, e in ipairs( Truth.EVENTS ) do d:RegisterEvent( e ) end
end

-- Less ready shows at once; back to ready once the wanted state held SETTLE seconds or Output.hold publishes, or at
-- once after our own cast (out.acts moved) (spec §3.2). `g.ready` is what shows.
local function settle( g, want, now, ver, acts )
    if want ~= g.want then g.want, g.since, g.ver, g.acts = want, now, ver, acts end
    if not want then g.ready = false
    elseif not g.ready and ( now - g.since >= SETTLE or ver - g.ver >= ns.Output.hold or acts ~= g.acts ) then g.ready = true end
    return g.ready
end

-- A spell change: the new state is shown with no debounce.
local function reset( g, want, now, ver, acts )
    g.want, g.ready, g.since, g.ver, g.acts = want, want, now, ver, acts
end

-- Shows or hides the veil when the dim changed.
local function applyDim( ov, conf )
    local dim = conf.truth.edge and ov.spell > 0 and not ov.dim.ready or false
    if dim ~= ov.dimShown then
        ov.dimShown = dim
        ov.veil:SetShown( dim )
    end
end

-- Starts or stops the proc mark when it changed: never on a dimmed icon (R3).
local function applyMark( ov )
    local mark = ov.mark.ready and not ov.dimShown
    if mark ~= ov.markShown then
        ov.markShown = mark
        if mark then Glower.AutoCastGlow_Start( ov.b, MARK, nil, nil, nil, nil, nil, KEY )
        else Glower.AutoCastGlow_Stop( ov.b, KEY ) end
    end
end

-- Puts the swipe the button should show on screen, when it changed: the real one while it runs and the style shows
-- timers (RM1: none while b.timersHidden), else the style's own back.
local function apply( ov )
    if not ov.dirty then return end
    ov.dirty = false
    local b = ov.b
    if ov.real and not b.timersHidden then
        ov.cdShown = true
        ov.cd:Show()
        b.Cooldown:Hide()
        -- last: an already-ended duration fires ov.done inside this call, which hands back to the style's swipe
        ov.cd:SetCooldownFromDurationObject( ov.dur ) -- the held duration object goes only here (spec §3.3)
    elseif ov.cdShown then
        ov.cd:Hide()
        b.Cooldown:Show()
        ov.cdShown = false
    end
end

-- The only fetch: on a spell or press change and on the cooldown events. The real cooldown shows only while the plain
-- flags say it runs past the GCD (R2); the press icon's includes the GCD, a queued icon's does not (§3.4, ruling 4).
local function swipe( ov, conf )
    ov.real, ov.dur, ov.dirty = false, nil, true
    if not ( conf.truth.swipes and ov.cd and ov.spell > 0 and not ov.charged ) then return end
    local info = C_Spell.GetSpellCooldown( ov.spell ) -- the hybrid: isActive and isOnGCD are plain
    if info and info.isActive and not info.isOnGCD then
        ov.dur = Display.C_Spell.GetSpellCooldownDuration( ov.spell, not ov.press )
        ov.real = ov.dur ~= nil -- a duration object is userdata, not a secret value (spec §3.3): nil-testing it is safe
    end
end

-- A charge spell (its swipe stays modelled until MD-CH): the spec schema defaults charges to 1 and keeps a function
-- value in funcs, so a plain 1 is the only uncharged value.
local function charged( def )
    if not def then return false end
    local funcs = rawget( def, "funcs" )
    return ( rawget( def, "charges" ) or 1 ) ~= 1 or ( funcs ~= nil and funcs.charges ~= nil )
end

local function clearOv( ov )
    if ov.veil then ov.veil:Hide() end
    ov.dimShown, ov.usable = false, true
    reset( ov.dim, true, 0, 0, 0 )
    if ov.markShown then Glower.AutoCastGlow_Stop( ov.b, KEY ) end
    ov.markShown, ov.glow = false, false
    reset( ov.mark, false, 0, 0, 0 )
    if ov.cd then ov.cd:Hide() end
    if ov.cdShown then ov.b.Cooldown:Show() end
    ov.spell, ov.press, ov.charged, ov.exactRank = 0, false, false, false
    ov.real, ov.dur, ov.cdShown, ov.dirty, ov.hid = false, nil, false, false, false
end

-- One real-swipe frame per button that has a Cooldown (contract §5.1), its look copied from the style's.
local function makeSwipe( ov, b )
    local cd = CreateFrame( "Cooldown", nil, b, "CooldownFrameTemplate" )
    cd:SetAllPoints( b )
    cd:SetFrameLevel( b.Cooldown:GetFrameLevel() )
    cd:SetDrawBling( false )
    cd:SetDrawEdge( false )
    cd:SetHideCountdownNumbers( b.Cooldown:GetHideCountdownNumbers() )
    if b.round then
        cd:SetSwipeTexture( CIRCLE )
        cd:SetUseCircularEdge( true )
    end
    ov.done = function()
        ov.real, ov.dur, ov.dirty = false, nil, true
        apply( ov )
    end
    cd:SetScript( "OnCooldownDone", ov.done )
    cd:Hide()
    ov.cd = cd
end

-- Attaches to `buttons` (the bound style's list): one overlay per button, kept per list in S.sets so a switch back to
-- a style reuses its overlays (WoW cannot free frames).
function Truth.Build( d, conf, buttons )
    local S = d.truthState
    if not S then
        S = { sets = {} }
        d.truthState = S
    end
    S.buttons = buttons
    local set = S.sets[ buttons ]
    if not set then
        set = {}
        S.sets[ buttons ] = set
    end
    for c = 1, #buttons do
        local ov, b = set[ c ], buttons[ c ]
        if not ov then
            ov = {}
            set[ c ] = ov
        end
        ov.b = b
        if not ov.top then
            ov.dim = { ready = true, want = true, since = 0, ver = 0, acts = 0 }
            ov.mark = { ready = false, want = false, since = 0, ver = 0, acts = 0 }
            ov.top = CreateFrame( "Frame", nil, b )
            ov.top:SetAllPoints( b )
            ov.top:SetFrameLevel( b:GetFrameLevel() + 3 )
            ov.veil = ov.top:CreateTexture( nil, "OVERLAY" )
            ov.veil:SetAllPoints( ov.top )
            ov.veil:SetTexture( b.round and CIRCLE or WHITE )
            ov.veil:SetVertexColor( 0, 0, 0, VEIL_ALPHA )
            ov.veil:Hide()
        end
        if b.Cooldown and not ov.cd then makeSwipe( ov, b ) end
        if ov.cd then ov.cd:SetSwipeColor( 0, 0, 0, conf.cooldownSwipeAlpha ) end
        clearOv( ov )
    end
    S.ov = set
    register( d )
    S.cleared = false
end

function Truth.Tick( d, conf, out, now )
    local S = d.truthState
    S.out = out -- for OnGameEvent, which is handed none
    local set, ver, acts = S.ov, out.version, out.acts
    for c = 1, #set do
        local ov = set[ c ]
        settle( ov.dim, ov.usable, now, ver, acts )
        settle( ov.mark, ov.glow and ov.usable, now, ver, acts )
        applyDim( ov, conf )
        applyMark( ov )
    end
end

-- Runs after the style's Draw. After a Clear (an unsubscribe), the next draw brings the events back.
function Truth.Draw( d, conf, out )
    local S = d.truthState
    if S.cleared then
        register( d )
        S.cleared = false
    end
    local blank = out.count == 0 or out.version == d.blankVersion
    local set, abilities = S.ov, Registry.Abilities()
    for c = 1, #set do
        local ov = set[ c ]
        local b = ov.b
        local i = blank and 0 or b.recIndex or 0
        local press = i == 1
        local rec = i >= 1 and i <= out.count and out.recs[ i ] or nil
        local spell = 0
        if rec and rec.actionName and rec.exact_time and not rec.item and ( rec.actionID or 0 ) > 0 then spell = rec.actionID end
        -- spell > 0: a published spell record (i within out.count); a slot past it keeps a stale resolved glow
        ov.glow = conf.truth.confirm and spell > 0 and ( press or b.isFocus == true ) and d.resolved[ i ].glow or false
        local def = spell > 0 and abilities[ rec.actionName ]
        local exact = def and rawget( def, "exactRank" ) or false
        if spell ~= ov.spell or exact ~= ov.exactRank then
            -- only a spell change shows its state undebounced; a press-only change keeps the settle (no blink)
            ov.spell, ov.exactRank = spell, exact
            ov.charged = spell > 0 and charged( def )
            local usable = exact and Facade.SpellRankUsable or C_Spell.IsSpellUsable
            ov.usable = spell == 0 or ( usable( spell ) ) and true or false
            local now = Facade.GetTime()
            reset( ov.dim, ov.usable, now, out.version, out.acts )
            reset( ov.mark, ov.glow and ov.usable, now, out.version, out.acts )
            applyDim( ov, conf )
            applyMark( ov )
            ov.press = press
            swipe( ov, conf )
        elseif press ~= ov.press then
            ov.press = press
            swipe( ov, conf ) -- the press icon's fetch includes the GCD (ruling 4)
        end
        local hid = b.timersHidden == true
        if hid ~= ov.hid then ov.hid, ov.dirty = hid, true end
        apply( ov )
        if ov.cdShown then b.Cooldown:Hide() end -- a style may re-show its own (Timeline's reveal)
    end
end

function Truth.OnGameEvent( d, conf, event, ... )
    local S = d.truthState
    local set, out, now = S.ov, S.out, Facade.GetTime()
    if event == "SPELL_UPDATE_USABLE" then
        if not out then return end
        for c = 1, #set do
            local ov = set[ c ]
            if ov.spell > 0 then
                local usable = ov.exactRank and Facade.SpellRankUsable or C_Spell.IsSpellUsable
                ov.usable = ( usable( ov.spell ) ) and true or false
                settle( ov.dim, ov.usable, now, out.version, out.acts )
                settle( ov.mark, ov.glow and ov.usable, now, out.version, out.acts )
                applyDim( ov, conf )
                applyMark( ov )
            end
        end
    elseif event == "SPELL_UPDATE_COOLDOWN" or event == "SPELL_UPDATE_CHARGES" then
        for c = 1, #set do
            local ov = set[ c ]
            if ov.spell > 0 then
                swipe( ov, conf )
                apply( ov )
            end
        end
    end
end

function Truth.Clear( d )
    local S = d.truthState
    if not S then return end
    for _, e in ipairs( Truth.EVENTS ) do d:UnregisterEvent( e ) end
    for c = 1, #S.ov do clearOv( S.ov[ c ] ) end
    S.cleared = true
end

local healthCurves = {}

local function newHealthCurve()
    if not Enum.LuaCurveType then return end
    local curve = Display.C_CurveUtil.CreateCurve()
    if curve then curve:SetType( Enum.LuaCurveType.Step ) end
    return curve
end

local function healthCurve( floor, percent, unit )
    local key = floor * 100 + percent
    local livingUnit = unit ~= "player" and floor == 0
    if livingUnit then key = -key end
    local curve = healthCurves[ key ]
    if not curve then
        curve = newHealthCurve()
        if curve then
            curve:AddPoint( 0, floor == 0 and not livingUnit and 1 or 0 )
            if livingUnit then
                curve:AddPoint( 2^-64, 1 ) -- At least one HP, even at a 64-bit maximum.
            elseif floor > 0 then
                curve:AddPoint( floor / 100 + 0.000001, 1 )
            end
            if percent == 100 then
                curve:AddPoint( 1, 1 )
            else
                curve:AddPoint( percent / 100 + 0.000001, 0 ) -- Include the threshold itself.
            end
            healthCurves[ key ] = curve
        end
    end
    return curve
end

local function applyHealthCurve( frame, unit, curve )
    if curve then
        local ok, alpha = pcall( Display.UnitHealthPercent, unit, false, curve )
        if ok and ( Facade.issecretvalue( alpha ) or type( alpha ) == "number" ) then
            frame:SetAlpha( alpha )
            return
        end
    end
    frame:SetAlpha( 0 )
end

-- The client combines the health band and the independent player-health minimum through frame inheritance.
local function setPlayerFloor( layer, floor )
    local gate = layer:GetParent()
    if floor then
        gate.curve = gate.curve or newHealthCurve()
        if gate.curve then
            gate.curve:ClearPoints()
            gate.curve:AddPoint( 0, 0 )
            gate.curve:AddPoint( floor / 100, 1 )
        end
    else
        gate:SetAlpha( 1 )
    end
    layer.playerFloor = floor
end

local function refreshHealthCue( cue, event, unit )
    if event == "PLAYER_EQUIPMENT_CHANGED" then unit = nil end -- The event's first argument is an inventory slot.
    if Facade.issecretvalue( unit ) or ( unit and unit ~= "player" and unit ~= "target" and unit ~= "pet" ) then return end
    local status = Hekili.Engine.Output.status
    local targetChanged = event == "PLAYER_TARGET_CHANGED" or cue.targetRevision ~= status.targetRevision
    local floorChanged = ( event == "UNIT_MAXHEALTH" and unit == "player" ) or event == "UNIT_STATS"
        or event == "PLAYER_EQUIPMENT_CHANGED" or cue.playerFloorRevision ~= status.playerFloorRevision
    local petChanged = event == "UNIT_PET" or event == "UNIT_TARGET" or cue.petHealthRevision ~= status.petHealthRevision
    for i = 1, cue.count do
        local layer = cue.layers[ i ]
        if ( layer.unit == "target" and targetChanged ) or ( layer.unit == "pet" and ( petChanged or targetChanged ) )
            or ( layer.playerFloor and ( floorChanged or targetChanged ) ) then
            -- Recheck combat eligibility and reprice health spends against a changed player maximum.
            layer:SetAlpha( 0 )
        else
            if not unit or unit == layer.unit then applyHealthCurve( layer, layer.unit, layer.curve ) end
            if layer.playerFloor and ( not unit or unit == "player" ) then
                local gate = layer:GetParent()
                applyHealthCurve( gate, "player", gate.curve )
            end
        end
    end
end

function Truth.DrawHealthCueCooldown( layer, choice, conf )
    if choice.gcdStart then
        if not layer.swipe then
            layer.swipe = CreateFrame( "Cooldown", nil, layer, "CooldownFrameTemplate" )
            layer.swipe:SetAllPoints( layer )
            layer.swipe:SetDrawBling( false )
            layer.swipe:SetDrawEdge( false )
            layer.swipe:SetHideCountdownNumbers( true )
            layer.swipe.noCooldownCount = true
        end
        layer.swipe:SetSwipeColor( 0, 0, 0, conf.cooldownSwipeAlpha )
        if layer.gcdStart ~= choice.gcdStart or layer.gcdDuration ~= choice.gcdDuration then
            layer.swipe:SetCooldown( choice.gcdStart, choice.gcdDuration )
            layer.swipe:Show()
        end
    elseif layer.gcdStart then
        layer.swipe:Hide()
    end
    layer.gcdStart, layer.gcdDuration = choice.gcdStart, choice.gcdDuration
end

function Truth.ClearHealthCue( d )
    local cue = d.healthCue
    if not cue or not cue.button then return end
    cue:UnregisterEvent( "UNIT_HEALTH" )
    cue:UnregisterEvent( "UNIT_MAXHEALTH" )
    cue:UnregisterEvent( "UNIT_STATS" )
    cue:UnregisterEvent( "PLAYER_EQUIPMENT_CHANGED" )
    cue:UnregisterEvent( "UNIT_PET" )
    cue:UnregisterEvent( "UNIT_TARGET" )
    cue:UnregisterEvent( "PLAYER_TARGET_CHANGED" )
    cue:Hide()
    cue.button, cue.watchesPet = nil, nil
end

-- When the normal buttons are hidden, draw the first action if it matches an eligible
-- personal buff and is executable now.
function Truth.DrawUpkeep( d, out, conf, upkeep, now )
    local rec = upkeep and out.count > 0 and out.recs[1]
    if rec and upkeep.actions then upkeep = upkeep.actions[ rec.actionName ] end
    local layer = d.upkeepCue
    if not rec or not upkeep or rec.actionName ~= upkeep.action or out.version == d.blankVersion or d.alpha == 0
        or not rec.exact_time or rec.exact_time > now or not C_Spell.IsSpellUsable( rec.actionID )
        or Facade.C_UnitAuras.GetPlayerAuraBySpellID( upkeep.ranks[1] ) then
        if layer then layer:Hide() end
        return
    end
    local timeline = d.style == ns.UI.Styles.timeline and d.styleFrames.timeline
    local button = d.Buttons[ timeline and timeline.press or 1 ]
    if not layer then
        layer = CreateFrame( "Frame", nil, d )
        layer.icon = layer:CreateTexture( nil, "ARTWORK" )
        layer.icon:SetAllPoints( layer )
        d.upkeepCue = layer
    end
    local changed = layer.button ~= button
    if changed then
        layer:ClearAllPoints()
        layer:SetAllPoints( button )
        layer:SetFrameLevel( button:GetFrameLevel() + 1 )
        layer.button = button
    end
    layer.action = upkeep.action
    if changed or layer.texture ~= rec.texture then
        layer.texture = rec.texture
        layer.icon:SetTexture( rec.texture )
        if button.texCoords then layer.icon:SetTexCoord( unpack( button.texCoords ) )
        else layer.icon:SetTexCoord( button.Texture:GetTexCoord() ) end
    end
    Hekili:SetRankBadge( layer, rec.actionName, layer.icon )
    d.style.DrawHealthCueDetails( layer, button, layer, conf, changed )
    layer:Show()
end

function Truth.DrawHealthCue( d, out, conf, allowed )
    local timeline = d.style == ns.UI.Styles.timeline and d.styleFrames.timeline
    local button, cues = d.Buttons[ timeline and timeline.press or 1 ], out.healthCues
    if not button or not cues or cues.n == 0 or out.version == d.blankVersion or d.alpha == 0 or Hekili.Pause then
        Truth.ClearHealthCue( d )
        return
    end

    local cue = d.healthCue
    if not cue then
        -- A cue-only publish hides the ordinary button. Anchor to its position but inherit visibility from the display.
        cue = CreateFrame( "Frame", nil, d )
        cue.layers, cue.count = {}, 0
        cue:SetScript( "OnEvent", refreshHealthCue )
        d.healthCue = cue
    end

    local changed = cue.button ~= button
    if changed then
        cue.button = button
        cue:ClearAllPoints()
        cue:SetAllPoints( button )
        cue:SetFrameLevel( button:GetFrameLevel() + 4 )
        cue:RegisterUnitEvent( "UNIT_MAXHEALTH", "player", "pet" )
        cue:RegisterUnitEvent( "UNIT_STATS", "player" )
        cue:RegisterEvent( "PLAYER_EQUIPMENT_CHANGED" )
        cue:RegisterUnitEvent( "UNIT_PET", "player" )
        cue:RegisterUnitEvent( "UNIT_TARGET", "target", "pet" )
        cue:RegisterEvent( "PLAYER_TARGET_CHANGED" )
    end

    if cue.targetRevision ~= cues.targetRevision or cue.petHealthRevision ~= cues.petHealthRevision
        or cue.playerFloorRevision ~= cues.playerFloorRevision then changed = true end
    cue.targetRevision, cue.petHealthRevision, cue.playerFloorRevision = cues.targetRevision, cues.petHealthRevision, cues.playerFloorRevision
    local count, playerFloor, targetFloor, watchesPet = 0, 0, 0, false
    for i = 1, cues.n do
        local choice = cues[ i ]
        local unit = choice.unit or "player"
        -- Only an unconditional lower band covers every smaller health value. Layer the rest in priority order.
        local floor = unit == "target" and targetFloor or unit == "player" and playerFloor or 0
        local curve = choice.texture and ( not allowed or allowed[ choice.action ] ) and healthCurve( floor, choice.percent, unit )
        if curve then
            count = count + 1
            if unit == "target" then targetFloor = choice.percent
            elseif unit == "player" then
                if not choice.playerFloor then playerFloor = choice.percent end
            else watchesPet = true end
            local layer = cue.layers[ count ]
            if not layer then
                local gate = CreateFrame( "Frame", nil, cue )
                gate:SetAllPoints( cue )
                layer = CreateFrame( "Frame", nil, gate )
                layer:SetAllPoints( cue )
                layer.icon = layer:CreateTexture( nil, "ARTWORK" )
                layer.icon:SetAllPoints( layer )
                cue.layers[ count ] = layer
            end
            if layer.playerFloor ~= choice.playerFloor then
                setPlayerFloor( layer, choice.playerFloor )
                changed = true
            end
            -- Different units can both satisfy a health band. Paint the earlier APL entry on top.
            local order = cues.n - i + 1
            if changed or layer.texture ~= choice.texture or layer.curve ~= curve or layer.unit ~= unit or layer.order ~= order or count > cue.count then
                layer.texture, layer.curve, layer.unit, layer.order = choice.texture, curve, unit, order
                -- Leave room for this layer's cooldown below the next higher-priority icon.
                layer:SetFrameLevel( cue:GetFrameLevel() + 2 * order )
                layer.icon:SetTexture( choice.texture )
                if button.texCoords then layer.icon:SetTexCoord( unpack( button.texCoords ) )
                else layer.icon:SetTexCoord( button.Texture:GetTexCoord() ) end
                layer:Show()
                changed = true
            end
            Hekili:SetRankBadge( layer, choice.action, layer.icon )
            d.style.DrawHealthCueDetails( layer, button, choice, conf, changed )
        end
    end
    for i = count + 1, cue.count do cue.layers[ i ]:Hide() end
    cue.count = count
    if count == 0 then
        Truth.ClearHealthCue( d )
    else
        if cue.watchesPet ~= watchesPet then
            -- The event facade filters two units per subscription. Filter all three here while a pet cue is present.
            if watchesPet then cue:RegisterEvent( "UNIT_HEALTH" )
            else cue:RegisterUnitEvent( "UNIT_HEALTH", "player", "target" ) end
            cue.watchesPet = watchesPet
        end
        if changed then
            refreshHealthCue( cue )
            cue:Show()
        end
    end
end

ns.UI.Truth = Truth
