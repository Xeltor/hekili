-- UI.lua
-- Dynamic UI Elements

local addon, ns = ...
local Facade = ns.Facade
local L = ns.L
local CreateFrame = Facade.CreateFrame
local C_Item, C_PetBattles, C_SpecializationInfo, C_Spell = Facade.C_Item, Facade.C_PetBattles, Facade.C_SpecializationInfo, Facade.C_Spell
local C_SpellActivationOverlay, C_VideoOptions = Facade.C_SpellActivationOverlay, Facade.C_VideoOptions
local GetFramerate, GetTime, HasOverrideActionBar, HasVehicleActionBar = Facade.GetFramerate, Facade.GetTime, Facade.HasOverrideActionBar, Facade.HasVehicleActionBar
local InCombatLockdown, IsInInstance, IsMounted, UnitCanAttack = Facade.InCombatLockdown, Facade.IsInInstance, Facade.IsMounted, Facade.UnitCanAttack
local UnitCastingInfo, UnitChannelInfo, UnitClass, UnitExists = Facade.UnitCastingInfo, Facade.UnitChannelInfo, Facade.UnitClass, Facade.UnitExists
local UnitHasVehicleUI, UnitIsDead, UnitOnTaxi = Facade.UnitHasVehicleUI, Facade.UnitIsDead, Facade.UnitOnTaxi
local Hekili = _G[ addon ]

local Registry = Hekili.Engine.Registry
local Published = Hekili.Engine.Output -- the published displays (the port), indexed by display id
local Status = Published.status

local FindUnitBuffByID, FindUnitDebuffByID = ns.FindUnitBuffByID, ns.FindUnitDebuffByID

-- Atlas/Textures
local AddTexString, GetTexString, AtlasToString, GetAtlasFile, GetAtlasCoords = ns.AddTexString, ns.GetTexString, ns.AtlasToString, ns.GetAtlasFile, ns.GetAtlasCoords

local frameStratas = ns.FrameStratas
local getInverseDirection = ns.getInverseDirection
local multiUnpack = ns.multiUnpack
local orderedPairs = ns.orderedPairs
local round = ns.round

local GetSpecialization = C_SpecializationInfo.GetSpecialization
local GetSpecializationInfo = C_SpecializationInfo.GetSpecializationInfo

local floor, format, insert = math.floor, string.format, table.insert

local HasVehicleActionBar, HasOverrideActionBar, IsInPetBattle, UnitHasVehicleUI, UnitOnTaxi = HasVehicleActionBar, HasOverrideActionBar, C_PetBattles.IsInBattle, UnitHasVehicleUI, UnitOnTaxi
local Tooltip = ns.Tooltip

-- The built-in displays' names as shown to the player (the ids stay English: frame names, profile keys).
local DISPLAY_NAMES = {
    Primary = L["Primary"],
    AOE = L["AOE"],
    Cooldowns = L["Cooldowns"],
    Interrupts = L["Interrupts"],
    Defensives = L["Defensives"],
}

local Masque, MasqueGroup
local _

function Hekili:GetScale()
    return PixelUtil.GetNearestPixelSize( 1, PixelUtil.GetPixelToUIUnitFactor(), 1 )
end


local movementData = {}

local function startScreenMovement(frame)
    movementData.origX,movementData.origY = select( 4, frame:GetPoint() )
    frame:StartMoving()
    movementData.fromX, movementData.fromY = select( 4, frame:GetPoint() )
    frame.Moving = true
end

local function stopScreenMovement(frame)
    local resolution = C_VideoOptions.GetCurrentGameWindowSize()
    local scrW, scrH = resolution.x, resolution.y

    local scale, pScale = Hekili:GetScale(), UIParent:GetScale()

    scrW = scrW / ( scale * pScale )
    scrH = scrH / ( scale * pScale )

    local limitX = ( scrW - frame:GetWidth() ) / 2
    local limitY = ( scrH - frame:GetHeight() ) / 2

    movementData.toX, movementData.toY = select( 4, frame:GetPoint() )
    frame:StopMovingOrSizing()
    frame.Moving = false
    frame:ClearAllPoints()
    frame:SetPoint( "CENTER", nil, "CENTER",
        max(-limitX, min(limitX, movementData.origX + (movementData.toX - movementData.fromX))),
        max(-limitY, min(limitY, movementData.origY + (movementData.toY - movementData.fromY))) )
    Hekili:SaveCoordinates()
end

local function Mover_OnMouseUp(self, btn)
    local obj = self.moveObj or self

    if (btn == "LeftButton" and obj.Moving) then
        stopScreenMovement(obj)
        Hekili:SaveCoordinates()
    elseif btn == "RightButton" then
        if obj:GetName() == "HekiliNotification" then
            LibStub( "AceConfigDialog-3.0" ):SelectGroup( "Hekili", "displays", "nPanel" )
            return
        elseif obj and obj.id then
            LibStub( "AceConfigDialog-3.0" ):SelectGroup( "Hekili", "displays", obj.id )
            return
        end
    end
end

local function Mover_OnMouseDown( self, btn )
    local obj = self.moveObj or self

    if Hekili.Config and btn == "LeftButton" and not obj.Moving then
        startScreenMovement(obj)
    end
end

local function Button_OnMouseUp( self, btn )
    local display = self.display
    local mover = _G[ "HekiliDisplay" .. display ]

    if (btn == "LeftButton" and mover.Moving) then
        stopScreenMovement(mover)

    elseif (btn == "RightButton") then
        if mover.Moving then
            stopScreenMovement(mover)
        end
        ns.UI.Notification:EnableMouse( Hekili.Config )
        GameTooltip:Hide()

    end

    Hekili:SaveCoordinates()
end

local function Button_OnMouseDown(self, btn)
    local display = self.display
    local mover = _G[ "HekiliDisplay" .. display ]

    if Hekili.Config and btn == "LeftButton" and not mover.Moving then
        startScreenMovement(mover)
    end
end

-- The mover handlers a style sets on its buttons (UI/Styles/Classic.lua).
ns.UI.Button_OnMouseUp, ns.UI.Button_OnMouseDown = Button_OnMouseUp, Button_OnMouseDown

-- The client rejects "NONE" as a SetFont flag ("" is plain); the Style dropdowns store "NONE" for None.
local function fontFlags( style )
    if style == nil or style == "NONE" then return "" end
    return style
end
ns.UI.FontFlags = fontFlags

--- Draws record `rec`'s icon on texture `tex`: the APL line's icon= (`rec.iconOverride`, a file ID) when it has one,
--- else `rec.texture`. No check here: the client's SetTexture returns true even for a missing file (owner probe
--- 2026-11-12); Scripts.lua checks a path at load. A style that ignores overrides calls tex:SetTexture( rec.texture ).
function ns.UI.SetRecTexture( tex, rec )
    tex:SetTexture( rec.iconOverride or rec.texture )
end

-- Classic, Timeline and calibration previews draw the same rank on the same icon bounds.
-- Keep both the tint and the label on the button itself, beneath its child cooldown frame.
function Hekili:SetRankBadge( frame, action, icon )
    local ability = action and Registry.Abilities()[ action ]
    local rank = ability and rawget( ability, "rankLabel" )
    local badge = icon.rankBadge
    if not rank then
        if badge and badge.rank then
            badge.tint:Hide()
            badge.text:Hide()
            badge.rank = nil
        end
        return
    end
    if not badge then
        badge = {
            tint = frame:CreateTexture( nil, "ARTWORK", nil, 1 ),
            text = frame:CreateFontString( nil, "OVERLAY" ),
        }
        icon.rankBadge = badge
        badge.tint:SetTexture( "Interface\\Buttons\\WHITE8X8" )
        badge.tint:SetVertexColor( 1, 0.66, 0.18, 0.30 )
        badge.tint:SetAllPoints( icon )
        if frame.Mask and icon == frame.Texture then badge.tint:AddMaskTexture( frame.Mask ) end
        badge.text:SetTextColor( 1, 0.94, 0.72 )
    end
    local w, h = icon:GetWidth(), icon:GetHeight()
    if w ~= badge.width or h ~= badge.height then
        badge.width, badge.height = w, h
        badge.text:SetFont( STANDARD_TEXT_FONT, math.max( 1, math.min( w, h ) * 0.27 ), "OUTLINE" )
        badge.text:ClearAllPoints()
        badge.text:SetPoint( "CENTER", icon, "TOPRIGHT", -w * 0.25, -h * 0.20 )
    end
    if rank ~= badge.rank then
        badge.rank = rank
        badge.text:SetText( rank )
        badge.tint:Show()
        badge.text:Show()
    end
    return rank
end

-- Calibration helpers preview this artwork with the same crop as the recommendation button.
Hekili.TargetSwapTexture = "Interface\\Addons\\Hekili\\Textures\\Cycle"
Hekili.TargetSwapPreviousTexture = "Interface\\Addons\\Hekili\\Textures\\CyclePrevious"

function ns.UI.IsStaleTargetSwap( rec, out )
    return ( rec.indicator == "cycle" or rec.cycleOrigin or Status.swapPending )
        and out.targetRevision ~= nil
        and ( out.targetRevision ~= Status.targetRevision or rec.swapOrigin and not ns.IsCurrentSwapOrigin( rec ) )
end

function ns.UI.BuildTargetSwap( b )
    if not b.TargetSwap then
        -- Switching targets is ready even during the spell's cooldown. Cover its swipe, tint and text,
        -- below Classic's health cues. The pause overlay still goes above the swap artwork.
        local layer = CreateFrame( "Frame", nil, b )
        layer:SetAllPoints( b )
        b.TargetSwap = layer:CreateTexture( nil, "ARTWORK" )
        b.TargetSwap:SetAllPoints( layer )
        if b.Mask then b.TargetSwap:AddMaskTexture( b.Mask ) end
        if b.Overlay then b.Overlay:SetParent( layer ) end
    end
    b.TargetSwap:GetParent():SetFrameLevel( b:GetFrameLevel() + 4 )
    b.TargetSwap:SetTexture( Hekili.TargetSwapTexture )
    b.TargetSwap:SetTexCoord( b.Texture:GetTexCoord() )
    b.TargetSwap:Hide()
end

function ns.UI.SetTargetSwap( b, show )
    if show then
        b.TargetSwap:Show()
        b.Keybinding:Hide() -- gamepad bindings can be anchored outside the button
    elseif b.swapShown then
        b.TargetSwap:Hide()
        b.Keybinding:Show()
    end
    b.swapShown = show
end

--- Sets keybinding text `text` on font string `fs` of icon `b`, at the keyboard anchor (`anchor`, offsets `x`, `y`);
--- a gamepad binding's pictures at the gamepad group `g`'s own (anchor, x, y), justified from it the same way. The points
--- change only when the kind of text, the anchor or the offsets do.
function ns.UI.SetKeybindingText( fs, b, text, anchor, x, y, g )
    if text ~= nil and g and ns.Gamepad.Is( text ) then
        anchor, x, y = g.anchor or anchor, g.x or x, g.y or y
    end
    if fs.kbAnchor ~= anchor or fs.kbX ~= x or fs.kbY ~= y then
        fs:ClearAllPoints()
        fs:SetPoint( anchor, b, anchor, x, y )
        fs:SetJustifyH( anchor:match( "RIGHT" ) and "RIGHT" or ( anchor:match( "LEFT" ) and "LEFT" or "CENTER" ) )
        fs:SetJustifyV( anchor:match( "TOP" ) and "TOP" or ( anchor:match( "BOTTOM" ) and "BOTTOM" or "MIDDLE" ) )
        fs.kbAnchor, fs.kbX, fs.kbY = anchor, x, y
    end
    fs:SetText( text )
end

function ns.StartConfiguration( external )
    Hekili.Config = true

    local scaleFactor = Hekili:GetScale()
    local ccolor = RAID_CLASS_COLORS[ select( 2, UnitClass( "player" ) ) ]

    -- Notification Panel
    ns.UI.Notification.Mover = ns.UI.Notification.Mover or CreateFrame( "Frame", "HekiliNotificationMover", ns.UI.Notification, "BackdropTemplate" )
    ns.UI.Notification.Mover:SetAllPoints( HekiliNotification )
    ns.UI.Notification.Mover:SetBackdrop( {
        bgFile = "Interface/Buttons/WHITE8X8",
        edgeFile = "Interface/Buttons/WHITE8X8",
        tile = false,
        tileSize = 0,
        edgeSize = 1,
        insets = { left = 0, right = 0, top = 0, bottom = 0 }
    } )

    ns.UI.Notification.Mover:SetBackdropColor( 0, 0, 0, .8 )
    ns.UI.Notification.Mover:SetBackdropBorderColor( ccolor.r, ccolor.g, ccolor.b, 1 )
    ns.UI.Notification.Mover:Show()

    local f = ns.UI.Notification.Mover

    if not f.Header then
        f.Header = f:CreateFontString( "HekiliNotificationHeader", "OVERLAY", "GameFontNormal" )
        local path = f.Header:GetFont()
        f.Header:SetFont( path, 18, "OUTLINE" )
    end
    f.Header:SetAllPoints( HekiliNotificationMover )
    f.Header:SetText( L["Notifications"] )
    f.Header:SetJustifyH( "CENTER" )
    f.Header:Show()

    if HekiliNotificationMover:GetFrameLevel() > HekiliNotification:GetFrameLevel() then
        local orig = HekiliNotificationMover:GetFrameLevel()
        HekiliNotification:SetFrameLevel(orig)
        HekiliNotificationMover:SetFrameLevel(orig-1)
    end

    ns.UI.Notification:EnableMouse( true )
    ns.UI.Notification:SetMovable( true )

    HekiliNotification:SetScript( "OnMouseDown", Mover_OnMouseDown )
    HekiliNotification:SetScript( "OnMouseUp", Mover_OnMouseUp )
    HekiliNotification:SetScript( "OnEnter", function( self )
        local H = Hekili

        if H.Config then
            Tooltip:SetOwner( self, "ANCHOR_TOPRIGHT" )

            Tooltip:SetText( L["Hekili: Notifications"] )
            Tooltip:AddLine( L["Left-click and hold to move."], 1, 1, 1 )
            Tooltip:AddLine( L["Right-click to open Notification panel settings."], 1, 1, 1 )
            Tooltip:Show()
        end
    end )
    HekiliNotification:SetScript( "OnLeave", function(self)
        Tooltip:Hide()
    end )

    Hekili:ProfileFrame( "NotificationFrame", HekiliNotification )

    for i, v in pairs( ns.UI.Displays ) do
        if v.Backdrop then
            v.Backdrop:Hide()
        end

        if v.Header then
            v.Header:Hide()
        end

        if ns.UI.Buttons[ i ] and ns.UI.Buttons[ i ][ 1 ] and Hekili.DB.profile.displays[ i ] then

            v.Backdrop = v.Backdrop or CreateFrame( "Frame", v:GetName().. "_Backdrop", UIParent, "BackdropTemplate" )
            v.Backdrop:ClearAllPoints()

            if not v:IsAnchoringRestricted() then
                v:EnableMouse( true )
                v:SetMovable( true )

                for id, btn in ipairs( ns.UI.Buttons[ i ] ) do
                    btn:EnableMouse( false )
                end

                local left, right, top, bottom = v.style.Perimeter( v )
                if left and right and top and bottom then
                    v.Backdrop:SetPoint( "LEFT", left, "LEFT", -2, 0 )
                    v.Backdrop:SetPoint( "RIGHT", right, "RIGHT", 2, 0 )
                    v.Backdrop:SetPoint( "TOP", top, "TOP", 0, 2 )
                    v.Backdrop:SetPoint( "BOTTOM", bottom, "BOTTOM", 0, -2 )
                else
                    v.Backdrop:SetWidth( v:GetWidth() + 2 )
                    v.Backdrop:SetHeight( v:GetHeight() + 2 )
                    v.Backdrop:SetPoint( "CENTER", v, "CENTER" )
                end
            end

            v.Backdrop:SetFrameStrata( v:GetFrameStrata() )
            v.Backdrop:SetFrameLevel( v:GetFrameLevel() + 1 )

            v.Backdrop.moveObj = v

            v.Backdrop:SetBackdrop( {
                bgFile = "Interface/Buttons/WHITE8X8",
                edgeFile = "Interface/Buttons/WHITE8X8",
                tile = false,
                tileSize = 0,
                edgeSize = 1,
                insets = { left = 0, right = 0, top = 0, bottom = 0 }
            } )

            local ccolor = RAID_CLASS_COLORS[ select(2, UnitClass("player")) ]

            if Hekili:IsDisplayActive( v.id, true ) then
                v.Backdrop:SetBackdropBorderColor( ccolor.r, ccolor.g, ccolor.b, 1 )
            else
                v.Backdrop:SetBackdropBorderColor( 0.5, 0.5, 0.5, 0.5 )
            end
            v.Backdrop:SetBackdropColor( 0, 0, 0, 0.8 )
            v.Backdrop:Show()

            v.Backdrop:SetScript( "OnMouseDown", Mover_OnMouseDown )
            v.Backdrop:SetScript( "OnMouseUp", Mover_OnMouseUp )
            v.Backdrop:SetScript( "OnEnter", function( self )
                local H = Hekili

                if H.Config then
                    Tooltip:SetOwner( self, "ANCHOR_TOPRIGHT" )

                    Tooltip:SetText( format( L["Hekili: %s"], DISPLAY_NAMES[ i ] or i ) )
                    Tooltip:AddLine( L["Left-click and hold to move."], 1, 1, 1 )
                    Tooltip:AddLine( format( L["Right-click to open %s display settings."], DISPLAY_NAMES[ i ] or i ), 1, 1, 1 )
                    if not H:IsDisplayActive( i, true ) then Tooltip:AddLine( L["This display is not currently active."], 0.5, 0.5, 0.5 ) end
                    Tooltip:Show()
                end
            end )
            v.Backdrop:SetScript( "OnLeave", function( self )
                Tooltip:Hide()
            end )
            v:Show()

            if not v.Header then
                v.Header = v.Backdrop:CreateFontString( "HekiliDisplay" .. i .. "Header", "OVERLAY", "GameFontNormal" )
                local path = v.Header:GetFont()
                v.Header:SetFont( path, 18, "OUTLINE" )
            end
            v.Header:ClearAllPoints()
            v.Header:SetAllPoints( v.Backdrop )

            if i == "Defensives" then v.Header:SetText( AtlasToString( "nameplates-InterruptShield" ) )
            elseif i == "Interrupts" then v.Header:SetText( AtlasToString( "voicechat-icon-speaker-mute" ) )
            elseif i == "Cooldowns" then v.Header:SetText( AtlasToString( "chromietime-32x32" ) )
            else v.Header:SetText( DISPLAY_NAMES[ i ] or i ) end

            v.Header:SetJustifyH("CENTER")
            v.Header:Show()
        else
            v:Hide()
        end
    end

    if not external then
        if not Hekili.OptionsReady then Hekili:RefreshOptions() end
        Hekili:EmbedCdmOptions() -- the Cooldown Manager panel reads the client's layout as the options open (Options.lua)

        local ACD = LibStub( "AceConfigDialog-3.0" )
        Hekili:WrapOptionsDialog() -- the spec tree's view (Options.lua), on a newer AceConfigDialog too
        ACD:SetDefaultSize( "Hekili", 800, 608 )
        ACD:Open( "Hekili" )

        local oFrame = ACD.OpenFrames["Hekili"].frame
        oFrame:SetResizeBounds( 800, 120 )

        ns.OnHideFrame = ns.OnHideFrame or CreateFrame( "Frame" )
        ns.OnHideFrame:SetParent( oFrame )
        ns.OnHideFrame:SetScript( "OnHide", function(self)
            ns.StopConfiguration()
            self:SetScript( "OnHide", nil )
            self:SetParent( nil )
            if not InCombatLockdown() then
                collectgarbage()
                Hekili:UpdateDisplayVisibility()
            else
                C_Timer.After( 0, function() Hekili:UpdateDisplayVisibility() end )
            end
        end )

        if not ns.OnHideFrame.firstTime then
            ACD:SelectGroup( "Hekili", "packs" )
            ACD:SelectGroup( "Hekili", "displays" )
            ACD:SelectGroup( "Hekili", "displays", "Multi" )
            ACD:SelectGroup( "Hekili", "general" )
            ns.OnHideFrame.firstTime = true
        end

        Hekili:ProfileFrame( "CloseOptionsFrame", ns.OnHideFrame )
    end

    Hekili:UpdateDisplayVisibility()
end

function Hekili:OpenConfiguration()
    ns.StartConfiguration()
end

function ns.StopConfiguration()
    Hekili.Config = false

    local scaleFactor = Hekili:GetScale()
    local mouseInteract = Hekili.Pause

    for id, display in pairs( Hekili.DisplayPool ) do
        display:EnableMouse( false )
        if not display:IsAnchoringRestricted() then display:SetMovable( true ) end

        if display.Header then
            display.Header:Hide()
        end
        if display.Backdrop then
            display.Backdrop:Hide()
        end

        if display.Buttons then -- nil after a failed style Build (bindStyle)
            for i, btn in ipairs( display.Buttons ) do
                btn:EnableMouse( mouseInteract )
                btn:SetMovable( false )
            end
        end
    end

    HekiliNotification:EnableMouse( false )
    HekiliNotification:SetMovable( false )
    -- StartConfiguration makes the Mover: absent when /hekili lock comes before any unlock.
    if HekiliNotification.Mover then HekiliNotification.Mover:Hide() end
end


do
    ns.UI.Menu = ns.UI.Menu or CreateFrame( "Frame", "HekiliMenu", UIParent, "UIDropDownMenuTemplate" )
    local menu = ns.UI.Menu

    Hekili:ProfileFrame( "HekiliMenu", menu )

    menu.info = {}

    menu.AddButton = UIDropDownMenu_AddButton
    menu.AddSeparator = UIDropDownMenu_AddSeparator

    local function SetDisplayMode( mode )
        Hekili.DB.profile.toggles.mode.value = mode
        if WeakAuras and WeakAuras.ScanEvents then WeakAuras.ScanEvents( "HEKILI_TOGGLE", "mode", mode ) end
        if ns.UI.Minimap then ns.UI.Minimap:RefreshDataText() end

        Hekili:UpdateDisplayVisibility()
        Hekili:ForceUpdate( "HEKILI_TOGGLE", true )
    end

    local function IsDisplayMode( p, mode )
        return Hekili.DB.profile.toggles.mode.value == mode
    end

    local menuData = {
        {
            isTitle = 1,
            text = "Hekili Forever", -- l10n: verbatim
            notCheckable = 1,
        },

        {
            text = L["Enable"],
            func = function () Hekili:Toggle() end,
            checked = function () return Hekili.DB.profile.enabled end,
        },

        {
            text = L["Pause"],
            func = function () return Hekili:TogglePause() end,
            checked = function () return Hekili.Pause end,
        },

        {
            isSeparator = 1,
        },

        {
            isTitle = 1,
            text = L["Display Mode"],
            notCheckable = 1,
        },

        {
            text = L["Auto"],
            func = function () SetDisplayMode( "automatic" ) end,
            checked = function () return IsDisplayMode( p, "automatic" ) end,
        },

        {
            text = L["Single"],
            func = function () SetDisplayMode( "single" ) end,
            checked = function () return IsDisplayMode( p, "single" ) end,
        },

        {
            text = L["AOE"],
            func = function () SetDisplayMode( "aoe" ) end,
            checked = function () return IsDisplayMode( p, "aoe" ) end,
        },

        {
            text = L["Dual"],
            func = function () SetDisplayMode( "dual" ) end,
            checked = function () return IsDisplayMode( p, "dual" ) end,
        },

        {
            text = L["Reactive"],
            func = function () SetDisplayMode( "reactive" ) end,
            checked = function () return IsDisplayMode( p, "reactive" ) end,
        },

        {
            isSeparator = 1,
        },

        {
            isTitle = 1,
            text = L["Toggles"],
            notCheckable = 1,
        },

        {
            text = L["Cooldowns"],
            func = function() Hekili:FireToggle( "cooldowns" ); ns.UI.Minimap:RefreshDataText() end,
            checked = function () return Hekili.DB.profile.toggles.cooldowns.value end,
        },

        {
            text = L["Minor CDs"],
            func = function() Hekili:FireToggle( "minor_cooldowns" ); ns.UI.Minimap:RefreshDataText() end,
            checked = function () return Hekili.DB.profile.toggles.minor_cooldowns.value end,
        },

        {
            text = L["Interrupts"],
            func = function() Hekili:FireToggle( "interrupts" ); ns.UI.Minimap:RefreshDataText() end,
            checked = function () return Hekili.DB.profile.toggles.interrupts.value end,
        },

        {
            text = L["Defensives"],
            func = function() Hekili:FireToggle( "defensives" ); ns.UI.Minimap:RefreshDataText() end,
            checked = function () return Hekili.DB.profile.toggles.defensives.value end,
        },

        {
            text = L["Potions"],
            func = function() Hekili:FireToggle( "potions" ); ns.UI.Minimap:RefreshDataText() end,
            checked = function () return Hekili.DB.profile.toggles.potions.value end,
        },

        {
            text = L["Movement"],
            func = function() Hekili:FireToggle( "movement" ); ns.UI.Minimap:RefreshDataText() end,
            checked = function () return Hekili.DB.profile.toggles.movement.value end,
            hidden = function () return not Registry.MovementSpec( Status.specID ) end,
        }
    }

    local specsParsed = false
    menu.args = {}

    UIDropDownMenu_SetDisplayMode( menu, "MENU" )

    function menu:initialize( level, list )
        if not level and not list then
            return
        end

        if level == 1 then
            if not specsParsed then
                -- Add specialization toggles where applicable.
                for i, spec in pairs( Registry.Specs() ) do
                    if i > 0 then
                        insert( menuData, {
                            isSeparator = 1,
                            hidden = function () return Status.specID ~= i end,
                        } )
                        insert( menuData, {
                            isTitle = 1,
                            text = spec.name,
                            notCheckable = 1,
                            hidden = function () return Status.specID ~= i end,
                        } )
                        insert( menuData, {
                            text = L["|TInterface\\Addons\\Hekili\\Textures\\Cycle:0|t Recommend Target Swaps"],
                            tooltipTitle = L["|TInterface\\Addons\\Hekili\\Textures\\Cycle:0|t Recommend Target Swaps"],
                            tooltipText = L["If checked, the |TInterface\\Addons\\Hekili\\Textures\\Cycle:0|t indicator may be displayed which means you should use the ability on a different target."],
                            tooltipOnButton = true,
                            func = function ()
                                local spec = rawget( Hekili.DB.profile.specs, i )
                                if spec then
                                    spec.cycle = not spec.cycle
                                    if Hekili.DB.profile.notifications.enabled then
                                        Hekili:Notify( format( L["Recommend Target Swaps: %s"], spec.cycle and L["ON"] or L["OFF"] ) )
                                    else
                                        Hekili:Print( format( L["Recommend Target Swaps: %s"], spec.cycle and L[" |cFF00FF00ENABLED|r."] or L[" |cFFFF0000DISABLED|r."] ) )
                                    end
                                end
                            end,
                            checked = function ()
                                local spec = rawget( Hekili.DB.profile.specs, i )
                                return spec.cycle
                            end,
                            hidden = function () return Status.specID ~= i end,
                        } )

                        local potionMenu = {
                            text = L["|T967533:0|t Preferred Potion"],
                            tooltipTitle = L["|T967533:0|t Preferred Potion"],
                            tooltipText = L["Select the potion you would like to use when the |cFFFFD100Potions|r toggle is enabled."],
                            tooltipOnButton = true,
                            hasArrow = true,
                            menuList = {},
                            notCheckable = true,
                            hidden = function () return Status.specID ~= i end,
                        }

                        for k, v in orderedPairs( Registry.PotionList() ) do
                            insert( potionMenu.menuList, {
                                text = v,
                                func = function ()
                                    Hekili.DB.profile.specs[ Status.specID ].potion = k
                                    for _, display in pairs( Hekili.DisplayPool ) do
                                        display:OnEvent( "HEKILI_MENU" )
                                    end
                                end,
                                checked = function ()
                                    return Hekili.DB.profile.specs[ Status.specID ].potion == k
                                end,
                            } )
                        end

                        insert( menuData, potionMenu )

                        -- Check for Toggles.
                        for n, setting in pairs( spec.settings ) do
                            if setting.info and ( not setting.info.arg or setting.info.arg() ) then
                                if setting.info.type == "toggle" then
                                    local name = type( setting.info.name ) == "function" and setting.info.name() or setting.info.name
                                    local submenu
                                    submenu = {
                                        text = name,
                                        tooltipTitle = name,
                                        tooltipText = type( setting.info.desc ) == "function" and setting.info.desc() or setting.info.desc,
                                        tooltipOnButton = true,
                                        func = function ()
                                            menu.args[1] = setting.name
                                            setting.info.set( menu.args, not setting.info.get( menu.args ) )

                                            local nm = type( setting.info.name ) == "function" and setting.info.name() or setting.info.name

                                            if Hekili.DB.profile.notifications.enabled then
                                                Hekili:Notify( nm .. ": " .. ( setting.info.get( menu.args ) and L["ON"] or L["OFF"] ) )
                                            else
                                                Hekili:Print( nm .. ": " .. ( setting.info.get( menu.args ) and L[" |cFF00FF00ENABLED|r."] or L[" |cFFFF0000DISABLED|r."] ) )
                                            end

                                            submenu.text = nm
                                            submenu.tooltipTitle = nm
                                            submenu.tooltipText = type( setting.info.desc ) == "function" and setting.info.desc() or setting.info.desc
                                        end,
                                        checked = function ()
                                            menu.args[1] = setting.name
                                            return setting.info.get( menu.args )
                                        end,
                                        hidden = function () return Status.specID ~= i end,
                                    }
                                    insert( menuData, submenu )

                                elseif setting.info.type == "select" then
                                    local name = type( setting.info.name ) == "function" and setting.info.name() or setting.info.name
                                    local submenu
                                    submenu = {
                                        text = name,
                                        tooltipTitle = name,
                                        tooltipText = type( setting.info.desc ) == "function" and setting.info.desc() or setting.info.desc,
                                        tooltipOnButton = true,
                                        hasArrow = true,
                                        menuList = {},
                                        notCheckable = true,
                                        hidden = function () return Status.specID ~= i end,
                                    }

                                    local values = setting.info.values
                                    if type( values ) == "function" then values = values() end

                                    if values then
                                        if setting.info.sorting then
                                            for _, k in orderedPairs( setting.info.sorting ) do
                                                local v = values[ k ]
                                                insert( submenu.menuList, {
                                                    text = v,
                                                    func = function ()
                                                        menu.args[1] = setting.name
                                                        setting.info.set( menu.args, k )

                                                        local nm = type( setting.info.name ) == "function" and setting.info.name() or setting.info.name
                                                        submenu.text = nm
                                                        submenu.tooltipTitle = nm
                                                        submenu.tooltipText = type( setting.info.desc ) == "function" and setting.info.desc() or setting.info.desc

                                                        for k, v in pairs( Hekili.DisplayPool ) do
                                                            v:OnEvent( "HEKILI_MENU" )
                                                        end
                                                    end,
                                                    checked = function ()
                                                        menu.args[1] = setting.name
                                                        return setting.info.get( menu.args ) == k
                                                    end,
                                                    hidden = function () return Status.specID ~= i end,
                                                } )
                                            end
                                        else
                                            for k, v in orderedPairs( values ) do
                                                insert( submenu.menuList, {
                                                    text = v,
                                                    func = function ()
                                                        menu.args[1] = setting.name
                                                        setting.info.set( menu.args, k )

                                                        local nm = type( setting.info.name ) == "function" and setting.info.name() or setting.info.name
                                                        submenu.text = nm
                                                        submenu.tooltipTitle = nm
                                                        submenu.tooltipText = type( setting.info.desc ) == "function" and setting.info.desc() or setting.info.desc

                                                        for k, v in pairs( Hekili.DisplayPool ) do
                                                            v:OnEvent( "HEKILI_MENU" )
                                                        end
                                                    end,
                                                    checked = function ()
                                                        menu.args[1] = setting.name
                                                        return setting.info.get( menu.args ) == k
                                                    end,
                                                    hidden = function () return Status.specID ~= i end,
                                                } )
                                            end
                                        end
                                    end

                                    insert( menuData, submenu )

                                elseif setting.info.type == "range" and type( setting.info.max or setting.info.softMax ) == "number" then -- no numeric ceiling: no slider

                                    local submenu = {
                                        text = type( setting.info.name ) == "function" and setting.info.name() or setting.info.name,
                                        tooltipTitle = type( setting.info.name ) == "function" and setting.info.name() or setting.info.name,
                                        tooltipText = type( setting.info.desc ) == "function" and setting.info.desc() or setting.info.desc,
                                        tooltipOnButton = true,
                                        notCheckable = true,
                                        hidden = function () return Status.specID ~= i end,
                                        hasArrow = true,
                                        menuList = {}
                                    }

                                    local slider = {
                                        text = type( setting.info.name ) == "function" and setting.info.name() or setting.info.name,
                                        tooltipTitle = type( setting.info.name ) == "function" and setting.info.name() or setting.info.name,
                                        tooltipText = type( setting.info.desc ) == "function" and setting.info.desc() or setting.info.desc,
                                        tooltipOnButton = true,
                                        notCheckable = true,
                                        hidden = function () return Status.specID ~= i end,
                                    }
                                    local cn = "HekiliSpec" .. i .. "Option" .. n
                                    local cf = CreateFrame( "Frame", cn, UIParent, "HekiliPopupDropdownRangeTemplate" )

                                    cf.Slider:SetAccessorFunction( function()
                                        menu.args[1] = setting.name
                                        return setting.info.get( menu.args )
                                    end )

                                    cf.Slider:SetMutatorFunction( function( val )
                                        menu.args[1] = setting.name
                                        return setting.info.set( menu.args, val )
                                    end )

                                    cf.Slider:SetMinMaxValues( setting.info.min or setting.info.softMin or 0, setting.info.max or setting.info.softMax )
                                    cf.Slider:SetValueStep( setting.info.step or 1 )
                                    cf.Slider:SetObeyStepOnDrag( true )

                                    cf.Slider:SetScript( "OnEnter", function( self )
                                        local tooltip = GetAppropriateTooltip()
                                        tooltip:SetOwner( cf.Slider, "ANCHOR_RIGHT", 0, 2 )
                                        GameTooltip_SetTitle( tooltip, slider.tooltipTitle )
                                        GameTooltip_AddNormalLine( tooltip, slider.tooltipText, true )
                                        tooltip:Show()
                                    end )

                                    cf.Slider:SetScript( "OnLeave", function( self )
                                        GameTooltip:Hide()
                                    end )

                                    slider.customFrame = cf

                                    insert( submenu.menuList, slider )

                                    insert( menuData, submenu )
                                end
                            end
                        end
                    end
                end
                specsParsed = true
            end
        end

        local use = list or menuData
        for i, data in ipairs( use ) do
            if not data.hidden or ( type( data.hidden ) == 'function' and not data.hidden() ) then
                if data.isSeparator then
                    menu.AddSeparator( level )
                else
                    menu.AddButton( data, level )
                end
            end
        end
    end
end


-- The addon compartment entry, the LDB data object and the minimap button (Core's OnInitialize calls this where
-- it built them before, so the order is unchanged).
function Hekili:CreateLaunchers()
    local LDB = LibStub( "LibDataBroker-1.1", true )
    local LDBIcon = LDB and LibStub( "LibDBIcon-1.0", true )

    Hekili_OnAddonCompartmentClick = function( btn, arg1, arg2, checked, button )
        button = button or arg1
        if button == "RightButton" then ns.StartConfiguration()
        else
            ToggleDropDownMenu( 1, nil, ns.UI.Menu, "cursor", 8, 5 )
        end
        GameTooltip:Hide()
    end

    local function GetDataText()
        local p = Hekili.DB.profile
        local m = p.toggles.mode.value
        local color = "FFFFD100"

        if p.toggles.minor_cooldowns.override then
            -- Don't show Minor CDs here if it's overridden by CDs anyway?
            return format( L["|c%s%s|r %sCD|r %sInt|r %sDef|r"], color,
                m == "single" and L["ST"] or ( m == "aoe" and L["AOE"] or ( m == "dual" and L["Dual"] or ( m == "reactive" and L["React"] or L["Auto"] ) ) ),
                p.toggles.cooldowns.value and "|cFF00FF00" or "|cFFFF0000",
                p.toggles.interrupts.value and "|cFF00FF00" or "|cFFFF0000",
                p.toggles.defensives.value and "|cFF00FF00" or "|cFFFF0000" )
        else
            return format( L["|c%s%s|r %sCD|r %smCD|r %sInt|r"],
                color,
                m == "single" and L["ST"] or ( m == "aoe" and L["AOE"] or ( m == "dual" and L["Dual"] or ( m == "reactive" and L["React"] or L["Auto"] ) ) ),
                p.toggles.cooldowns.value and "|cFF00FF00" or "|cFFFF0000",
                p.toggles.minor_cooldowns.value and "|cFF00FF00" or "|cFFFF0000",
                p.toggles.interrupts.value and "|cFF00FF00" or "|cFFFF0000" )
        end
    end

    Hekili_OnAddonCompartmentEnter = function( addonName, button )
        GameTooltip:SetOwner( AddonCompartmentFrame )
        GameTooltip:AddDoubleLine( "Hekili Forever", GetDataText() ) -- l10n: verbatim
        GameTooltip:AddLine( L["|cFFFFFFFFLeft-click to make quick adjustments.|r"] )
        GameTooltip:AddLine( L["|cFFFFFFFFRight-click to open the options interface.|r"] )
        GameTooltip:Show()
    end

    Hekili_OnAddonCompartmentLeave = function( addonName, button )
        GameTooltip:Hide()
    end

    AddonCompartmentFrame:RegisterAddon({
        text = "Hekili Forever", -- l10n: verbatim
        icon = "Interface\\AddOns\\Hekili\\Textures\\HekiliForever",
        registerForAnyClick = true,
        notCheckable = true,
        func = Hekili_OnAddonCompartmentClick,
        funcOnEnter = Hekili_OnAddonCompartmentEnter,
        funcOnLeave = Hekili_OnAddonCompartmentLeave
    } )

    if LDB then
        ns.UI.Minimap = ns.UI.Minimap or LDB:NewDataObject( "Hekili", {
            type = "data source",
            text = "Hekili Forever", -- l10n: verbatim
            icon = "Interface\\ICONS\\spell_nature_bloodlust",
            OnClick = Hekili_OnAddonCompartmentClick,
            OnEnter = function( self )
                GameTooltip:SetOwner( self )
                GameTooltip:AddDoubleLine( "Hekili Forever", ns.UI.Minimap.text ) -- l10n: verbatim
                GameTooltip:AddLine( L["|cFFFFFFFFLeft-click to make quick adjustments.|r"] )
                GameTooltip:AddLine( L["|cFFFFFFFFRight-click to open the options interface.|r"] )
                GameTooltip:Show()
            end,
            OnLeave = Hekili_OnAddonCompartmentLeave
        } )

        function ns.UI.Minimap:RefreshDataText()
            self.text = GetDataText()
        end

        ns.UI.Minimap:RefreshDataText()

        if LDBIcon then
            LDBIcon:Register( "Hekili", ns.UI.Minimap, self.DB.profile.iconStore )
        end
    end
end





do
    ns.UI.Displays = ns.UI.Displays or {}
    local dPool = ns.UI.Displays
    Hekili.DisplayPool = dPool

    -- Every display's subscriber to the engine's publishes (Engine/Output.lua), one function so a rebuilt display
    -- resubscribes the same one; the draw happens on the display's next OnUpdate.
    local function onPublish( name )
        dPool[ name ].NewRecommendations = true
    end

    -- A custom display has no engine output: it draws this empty one (stock gave it an empty queue).
    local noOutput = { version = 0, count = 0, recs = {} }

    local function clearTargetReturn( d )
        if d.returning then
            d.TargetReturn:Hide()
            d.returning = nil
            d.returnHiddenAt = GetTime()
            d.NewRecommendations = true
        end
    end

    local function wantsTargetReturn( d, conf )
        -- A duplicate target event can arrive after the previous key has already been pressed. Keep a
        -- confirmed cue continuous until the engine distinguishes a new target, so it cannot fire twice.
        return Status.targetNavigation == "cycle_previous" and Status.navigationStep
            and ( Status.navigationRevision == Status.targetRevision or d.returning and d.returnStep == Status.navigationStep )
            and Status.combat and not Hekili.Pause and not Hekili.Config and Hekili:GetActiveSpecOption( "cycle" )
            and ( d.style == ns.UI.Styles.classic or d.style == ns.UI.Styles.timeline )
            and Hekili.Engine.StyleGroup( conf, "indicators" ).enabled
    end

    local function clearUpkeep( d )
        if d.upkeepCue then
            d.upkeepCue:Hide()
            d.upkeepCue.button = nil
        end
    end

    -- Unsubscribed: hide the icons and draw nothing until the next publish, so a re-shown display starts blank
    -- (stock cleared every queue each cycle) instead of showing the set it last drew.
    local function unsubscribe( d )
        clearTargetReturn( d )
        clearUpkeep( d )
        local out = Published[ d.id ]
        if out then Hekili.Engine.Unsubscribe( d.id, d.OnPublish ) end
        d.blankVersion = ( out or noOutput ).version
        d.style.Clear( d )
        if d.truthOn then ns.UI.Truth.Clear( d ) end
        ns.UI.Truth.ClearHealthCue( d )
    end

    local recipientEvents = {
        PLAYER_TARGET_CHANGED = true, PLAYER_FOCUS_CHANGED = true, UPDATE_MOUSEOVER_UNIT = true,
        PLAYER_SOFT_FRIEND_CHANGED = true, PLAYER_SOFT_INTERACT_CHANGED = true, CVAR_UPDATE = true,
    }

    local function unsafeSelfCast( out, actions )
        local abilities = Registry.Abilities()
        local first = out.count > 0 and out.recs[1].actionName
        if actions[first] and not Hekili:CanSelfCastHelpfulSpell( abilities[first].id ) then return true end
        local cues = out.healthCues
        for i = 1, cues and cues.n or 0 do
            local action = cues[i].action
            if actions[action] and not Hekili:CanSelfCastHelpfulSpell( abilities[action].id ) then return true end
        end
        return false
    end

    local function retireUnsafeSelfCast( d, out )
        local tree = Registry.Specs()[ Status.specID ]
        local policy = tree and tree.recoveryDisplay
        if d.alpha <= 0 or not policy or not policy.selfCast or not out or out.version == d.blankVersion then return end
        if unsafeSelfCast( out, policy.selfCast ) then
            unsubscribe( d )
            d:UpdateAlpha()
            Hekili:ForceUpdate( "SELF_CAST_RECIPIENT_CHANGED", true )
        end
    end

    local alphaUpdateEvents = {
        PET_BATTLE_OPENING_START = 1,
        PET_BATTLE_CLOSE = 1,
        BARBER_SHOP_OPEN = 1,
        BARBER_SHOP_CLOSE = 1,

        PLAYER_GAINS_VEHICLE_DATA = 1,
        PLAYER_LOSES_VEHICLE_DATA = 1,
        UNIT_ENTERING_VEHICLE = 1,
        UNIT_ENTERED_VEHICLE = 1,
        UNIT_EXITED_VEHICLE = 1,
        UNIT_EXITING_VEHICLE = 1,
        VEHICLE_ANGLE_SHOW = 1,
        VEHICLE_UPDATE = 1,
        UPDATE_VEHICLE_ACTIONBAR = 1,
        UPDATE_OVERRIDE_ACTIONBAR = 1,
        CLIENT_SCENE_OPENED = 1,
        CLIENT_SCENE_CLOSED = 1,

        PLAYER_TARGET_CHANGED = 1,

        PLAYER_ENTERING_WORLD = 1,
        PLAYER_REGEN_ENABLED = 1,
        PLAYER_REGEN_DISABLED = 1,

        ACTIVE_TALENT_GROUP_CHANGED = 1,

        ZONE_CHANGED = 1,
        ZONE_CHANGED_INDOORS = 1,
        ZONE_CHANGED_NEW_AREA = 1,

        PLAYER_CONTROL_LOST = 1,
        PLAYER_CONTROL_GAINED = 1,

        PLAYER_MOUNT_DISPLAY_CHANGED = 1,
        UPDATE_ALL_UI_WIDGETS = 1,
    }

    local kbEvents = {
        ACTIONBAR_PAGE_CHANGED = 1,
        ACTIONBAR_UPDATE_STATE = 1,
        SPELLS_CHANGED = 1,
        UPDATE_SHAPESHIFT_FORM = 1,
    }

    -- Opportunity for Performance Preference, maybe.
    local pulseDisplay = 0.25
    local function CalculateAlpha( id )
        if IsInPetBattle() or Hekili.Barber or Hekili.ClientScene or UnitHasVehicleUI( "player" ) or HasVehicleActionBar() or HasOverrideActionBar() or UnitOnTaxi( "player" ) or not Hekili:IsDisplayActive( id ) then
            return 0
        end

        local prof = Hekili.DB.profile
        local conf = prof.displays[ id ]
        local spec = Status.specID and prof.specs[ Status.specID ]
        local aoe  = spec and spec.aoe or 3

        local _, zoneType = IsInInstance()

        if not conf.enabled then
            return 0

        elseif id == "AOE" and Hekili:GetToggleState( "mode" ) == "reactive" and Hekili:GetNumTargets() < aoe then
            return 0
        end

        local vis = ( zoneType == "pvp" or zoneType == "arena" ) and conf.visibility.pvp or conf.visibility.pve
        local advanced = conf.visibility.advanced
        local hiddenMounted = advanced and vis.hideMounted and IsMounted()
        local pulling = Status.pullTargetRevision == Status.targetRevision
        local alpha
        if not advanced then
            alpha = vis.alpha
        elseif hiddenMounted then
            alpha = 0
        elseif id == "Primary" and wantsTargetReturn( dPool.Primary, conf ) then
            -- The forward cue was visible in combat. Keep just its return cue visible after leaving the pack.
            alpha = math.max( vis.combatTarget, vis.combat, vis.target, vis.always )
        elseif vis.combatTarget > 0 and ( pulling
            or Status.combat and UnitExists( "target" ) and not UnitIsDead( "target" ) and UnitCanAttack( "player", "target" ) ) then
            alpha = vis.combatTarget
        elseif vis.combat > 0 and ( Status.combat or pulling ) then
            alpha = vis.combat
        elseif vis.target > 0 and UnitExists( "target" ) and not UnitIsDead( "target" ) and UnitCanAttack( "player", "target" ) then
            alpha = vis.target
        else
            alpha = vis.always
        end
        if alpha > 0 then return alpha end

        local tree = Registry.Specs()[ Status.specID ]
        local recovery = tree and tree.recoveryDisplay
        local upkeep = recovery and id == "Primary" and recovery.upkeep
        if type( upkeep ) == "function" then
            -- A pack can open the hidden display for one eligible situational spell.
            if dPool[id].style.DrawHealthCueDetails and not Hekili.Pause and not Hekili.Config then
                local cue = upkeep( Status.specKey )
                if cue then
                    local configured = advanced and math.max( vis.combatTarget, vis.combat, vis.target, vis.always ) or vis.alpha
                    return configured > 0 and configured or 1, nil, cue
                end
            end
            upkeep = nil
        end
        if not advanced or hiddenMounted then return 0 end

        -- Keep only eligible self-care cues when normal visibility hides the queue, including
        -- during a fight without an attackable target. The client can draw protected health bands.
        local defenses = prof.toggles.defensives
        local showsDefenses = recovery and ( recovery.spells or recovery.combat )
            and defenses.value and id == ( defenses.separate and "Defensives" or "Primary" )
        if recovery and ( showsDefenses or upkeep )
            and ( dPool[id].style == ns.UI.Styles.classic or dPool[id].style == ns.UI.Styles.timeline )
            and zoneType ~= "pvp" and zoneType ~= "arena"
            and not Hekili.Pause and not Hekili.Config and not IsMounted() and not Facade.UnitIsDeadOrGhost( "player" ) then
            local alpha = math.max( vis.combatTarget, vis.combat, vis.target )
            if alpha > 0 then
                local spells
                if showsDefenses then
                    if Status.combat or InCombatLockdown() then
                        if Facade.UnitAffectingCombat( "player" ) == true then spells = recovery.combat end
                    elseif recovery.spells then
                        local hp = Facade.PlayerHealthFraction()
                        if hp and hp > 0 and hp <= recovery.below / 100 then spells = recovery.spells end
                    end
                end
                -- Subscribe for a missing trained self-buff. Only the rotation can select it for this role and pull.
                if upkeep and ( not upkeep.eligible or upkeep.eligible() ) and Facade.KnownRank( upkeep.ranks ) > 0
                    and not Facade.C_UnitAuras.GetPlayerAuraBySpellID( upkeep.ranks[1] ) then
                    return alpha, spells, upkeep
                elseif spells then
                    return alpha, spells
                end
            end
        end
        return 0
    end

    local numDisplays = 0

    -- The engine raises TARGET_COUNT_CHANGED (Targets.lua); registered on the all-specs spec so a spec change, which
    -- rebuilds the spec hooks without rebuilding the UI, keeps it.
    Registry.Specs()[ 0 ]:RegisterHook( "TARGET_COUNT_CHANGED", function()
        if Hekili:GetToggleState( "mode" ) == "reactive" then HekiliDisplayAOE:UpdateAlpha() end
    end, true )

    -- Engine.Output.status can wake a hidden display on a projectile launch, combat change or spec change.
    local seenSpec, seenCombat, seenPull, seenNavigation
    ns.Output.Subscribe( "status", function( _, _, st )
        if st.specID ~= seenSpec then
            seenSpec, seenCombat, seenPull = st.specID, st.combat, st.pullTargetRevision
            Hekili:UpdateDisplayVisibility()
            -- the open options mark the active spec (its Activate button, its row in the tree): redraw them
            if LibStub( "AceConfigDialog-3.0" ).OpenFrames[ "Hekili" ] then
                LibStub( "AceConfigRegistry-3.0" ):NotifyChange( "Hekili" )
            end
        elseif st.combat ~= seenCombat or st.pullTargetRevision ~= seenPull then
            seenCombat, seenPull = st.combat, st.pullTargetRevision
            for _, d in pairs( dPool ) do d:UpdateAlpha() end
        end
        if st.targetNavigation ~= seenNavigation then
            seenNavigation = st.targetNavigation
            local primary = dPool.Primary
            if primary and primary.Active then primary:UpdateAlpha() end
        end
    end, true )

    -- Binds the display's style and builds it; the list it returns is the display's buttons (ns.UI.Buttons[ id ]).
    -- No style named (a profile older than styles) draws classic; an unknown name draws classic and says so. A switch
    -- clears the old style first, so nothing it drew stays on screen.
    local function bindStyle( d, conf )
        clearTargetReturn( d )
        clearUpkeep( d )
        local style = ns.UI.Styles[ conf.style ]
        if not style then
            if conf.style ~= nil and conf.style ~= d.styleWarned then -- once per unknown name, not on every rebuild
                d.styleWarned = conf.style
                Hekili:Notify( format( L["Display %s: unknown style '%s', drawn as classic."], d.id, tostring( conf.style ) ) )
            end
            style = ns.UI.Styles.classic
        end
        if d.style and d.style ~= style then d.style.Clear( d ) end
        d.style = style
        d.styleState = d.styleState or {} -- per-display scratch, shared by every style the display has bound
        d.styleFrames = d.styleFrames or {} -- per style name, the frames it built (WoW cannot free frames)
        if d.truthOn then ns.UI.Truth.Clear( d ) end -- what the layer drew on the old buttons goes with them
        ns.UI.Truth.ClearHealthCue( d )
        -- A raising Build leaves no buttons and OnUpdate draws nothing; the original error still reaches the handler, once.
        local ok, built = xpcall( function() return d.style.Build( d, conf ) end, geterrorhandler() ) -- a rebuild, not a frame: the closure is fine
        d.buildFailed = not ok
        if not ok then
            ns.UI.Buttons[ d.id ] = nil
            d.Buttons = nil
            d.truthOn = false
            return
        end
        ns.UI.Buttons[ d.id ] = built
        d.Buttons = built
        if d.id == "Primary" and ( style == ns.UI.Styles.classic or style == ns.UI.Styles.timeline ) then
            -- The selected enemy can have no spell recommendations at all. Anchor to the button but inherit
            -- visibility from the display so the previous-target cue survives the empty queue.
            d.TargetReturn = d.TargetReturn or d:CreateTexture( nil, "OVERLAY" )
            d.TargetReturn:SetTexture( Hekili.TargetSwapPreviousTexture )
            d.TargetReturn:Hide()
        end
        -- Modern (spec §5.1, M2): core's layer over whichever style is bound, only while its toggle is on
        d.truthOn = conf.truth.enabled == true
        if d.truthOn then ns.UI.Truth.Build( d, conf, d.Buttons ) end
    end

    function Hekili:CreateDisplay( id )
        local conf = rawget( self.DB.profile.displays, id )
        if not conf then return end

        if not dPool[ id ] then
            numDisplays = numDisplays + 1
            dPool[ id ] = CreateFrame( "Frame", "HekiliDisplay" .. id, UIParent )
            dPool[ id ].index = numDisplays

            Hekili:ProfileFrame( "HekiliDisplay" .. id, dPool[ id ] )
        end
        local d = dPool[ id ]

        d.id = id
        d.alpha = 0
        d.numIcons = conf.numIcons

        -- the style's Build sizes the frame
        d:ClearAllPoints()

        d:SetPoint( "CENTER", UIParent, "CENTER", conf.x or 0, conf.y or -225 )
        d:SetParent( UIParent )

        d:SetFrameStrata( conf.frameStrata or "MEDIUM" )
        d:SetFrameLevel( conf.frameLevel or ( 10 * d.index ) )

        if not d:IsAnchoringRestricted() then
            d:SetClampedToScreen( true )
            d:EnableMouse( false )
            d:SetMovable( true )
        end

        d.OnPublish = onPublish


        function d:OnUpdate( elapsed )
            local out = Published[ self.id ] or noOutput
            if self.buildFailed or not self.Buttons or not Hekili.PLAYER_ENTERING_WORLD then
                return
            end

            local profile = Hekili.DB.profile
            local conf = profile.displays[ self.id ]

            self.timer = ( self.timer or 0 ) - elapsed
            self.alphaCheck = self.alphaCheck - elapsed

            if self.alphaCheck <= 0 then
                self.alphaCheck = 0.5
                self:UpdateAlpha()
            end

            local style, now = self.style, GetTime()
            if self.NewRecommendations then retireUnsafeSelfCast( self, out ) end
            if self.recoveryOnly or self.upkeepOnly then
                if self.NewRecommendations or self.timer < 0 then
                    self.NewRecommendations = nil
                    self.timer = pulseDisplay
                    local current = out.targetRevision == Status.targetRevision
                    ns.UI.Truth.DrawUpkeep( self, out, conf, current and self.upkeepVersion ~= out.version and self.upkeepOnly, now )
                    if current and self.recoveryOnly then
                        ns.UI.Truth.DrawHealthCue( self, out, conf, self.recoveryOnly )
                    else
                        ns.UI.Truth.ClearHealthCue( self )
                    end
                end
                return
            end
            if self.TargetReturn and self.alpha > 0 and wantsTargetReturn( self, conf ) then
                if self.returnStep ~= Status.navigationStep then
                    -- SBF issues one reverse key per continuous image. Give two distinct requests a
                    -- visible release even when two forecasts finish within the same rendered frame.
                    local hiddenAt = self.returning and now or self.returnHiddenAt
                    self.nextReturnAt = hiddenAt and hiddenAt + 0.4
                    self.returnStep = Status.navigationStep
                end
                if not self.returning then
                    local timeline = conf.style == "timeline" and self.styleFrames.timeline
                    local button = self.Buttons[ timeline and timeline.press or 1 ]
                    style.Clear( self )
                    if self.truthOn then ns.UI.Truth.Clear( self ) end
                    ns.UI.Truth.ClearHealthCue( self )
                    self.TargetReturn:ClearAllPoints()
                    self.TargetReturn:SetAllPoints( button )
                    self.TargetReturn:SetTexCoord( button.Texture:GetTexCoord() )
                    self.returning = true
                end
                if self.nextReturnAt and now >= self.nextReturnAt then self.nextReturnAt = nil end
                self.TargetReturn:SetShown( not self.nextReturnAt )
                return
            end
            clearTargetReturn( self )
            -- What to show (UI/Resolve.lua) is asked of the client only when the style is about to draw.
            local draw = self.NewRecommendations or self.timer < 0
            if draw then ns.UI.Resolve( self, conf, out, now ) end
            style.Tick( self, conf, out, now, elapsed )
            if self.truthOn then ns.UI.Truth.Tick( self, conf, out, now ) end

            if draw then
                self.timer = pulseDisplay
                style.Draw( self, conf, out, Status )
                if self.truthOn then ns.UI.Truth.Draw( self, conf, out ) end
                if out.healthCues and style.DrawHealthCueDetails then
                    ns.UI.Truth.DrawHealthCue( self, out, conf )
                end
                if self.id == "Primary" and ( style == ns.UI.Styles.classic or style == ns.UI.Styles.timeline )
                    and self.alpha > 0 and not Hekili.Pause and not Hekili.Config
                    and out.count > 0 and out.recs[ 1 ].indicator == "cycle" then
                    local timeline = style == ns.UI.Styles.timeline and self.styleFrames.timeline
                    local button = self.Buttons[ timeline and timeline.press or 1 ]
                    if button and button.recIndex == 1 and button.swapShown then
                        Hekili.Engine.TargetSwapShown( self.id, out.recs[ 1 ] )
                    end
                end
            end
        end

        Hekili:ProfileCPU( "HekiliDisplay" .. id .. ":OnUpdate", d.OnUpdate )

        function d:UpdateAlpha()
            if not self.Active then
                self:SetAlpha( 0 )
                self:Hide()
                self.alpha = 0
                unsubscribe( self )
                return
            end

            local preAlpha = self.alpha or 0
            local newAlpha, recoveryOnly, upkeepOnly = CalculateAlpha( self.id )
            if self.upkeepOnly ~= upkeepOnly then
                if upkeepOnly then
                    self:RegisterUnitEvent( "UNIT_AURA", "player" )
                    self:RegisterEvent( "GROUP_ROSTER_UPDATE" )
                    self:RegisterEvent( "PLAYER_ROLES_ASSIGNED" )
                else
                    self:UnregisterEvent( "UNIT_AURA" )
                    self:UnregisterEvent( "GROUP_ROSTER_UPDATE" )
                    self:UnregisterEvent( "PLAYER_ROLES_ASSIGNED" )
                end
            end
            if recoveryOnly ~= self.recoveryOnly or upkeepOnly ~= self.upkeepOnly then
                unsubscribe( self )
                self.recoveryOnly, self.upkeepOnly = recoveryOnly, upkeepOnly
                self.NewRecommendations = true
                if newAlpha > 0 then Hekili:ForceUpdate( "RECOVERY_DISPLAY_CHANGED" ) end
            end

            if preAlpha > 0 and newAlpha == 0 then
                self:SetAlpha( 0 )
                self.alphaCheck = 0.5
            else
                if preAlpha == 0 and newAlpha > 0 then
                    Hekili:ForceUpdate( "DISPLAY_ALPHA_CHANGED:" .. d.id .. ":" .. preAlpha .. ":" .. newAlpha .. ":" .. GetTime() )
                end
                self:SetAlpha( newAlpha )
                self:Show()
            end

            self.alpha = newAlpha

            -- Subscribed (the engine computes this display) exactly while Active and visible.
            if newAlpha == 0 then unsubscribe( self )
            elseif Published[ self.id ] then
                local style = self.style
                local needs = style and style.needs
                if style and style.NeedsFor then needs = style.NeedsFor( self.id, Hekili.DB.profile.displays[ self.id ] ) end
                ns.Output.Subscribe( self.id, self.OnPublish, nil, needs ) -- Hekili's own slot: an outside subscriber never takes it
            end
        end

        function d:OnEvent( event, ... )
            if self.buildFailed or not self.Buttons then return end -- a failed style Build (bindStyle): nothing to update

            local conf = Hekili.DB.profile.displays[ self.id ]

            -- The buff can have landed, a meal can have started, or another tank can now own this pull.
            if self.upkeepOnly and ( event == "UNIT_AURA" or event == "GROUP_ROSTER_UPDATE" or event == "PLAYER_ROLES_ASSIGNED" ) then
                self.upkeepVersion = Published[self.id].version
                if self.upkeepCue then self.upkeepCue:Hide() end
                Hekili:ForceUpdate( "UPKEEP_STATE_CHANGED", true )
            end
            -- A heal on the last forecast could now select an ally.
            if recipientEvents[event] then retireUnsafeSelfCast( self, Published[self.id] ) end
            if kbEvents[ event ] then
                self.style.UpdateKeybindings( self )
                if event == "UPDATE_SHAPESHIFT_FORM" and self.id == "Primary" then
                    self:UpdateAlpha()
                end

            elseif alphaUpdateEvents[ event ] then
                if event == "PLAYER_TARGET_CHANGED" then
                    -- Retire the old target's swap cue on the next draw, even if the new forecast is still running.
                    self.NewRecommendations = true
                end
                if event == "CLIENT_SCENE_OPENED" then
                    if ... == 1 then -- Minigame.
                        Hekili.ClientScene = true
                    end
                elseif event == "CLIENT_SCENE_CLOSED" then
                    Hekili.ClientScene = nil
                end

                self:UpdateAlpha()

            end

            self.style.OnGameEvent( self, conf, event, ... )
            if self.truthOn then ns.UI.Truth.OnGameEvent( self, conf, event, ... ) end
        end

        Hekili:ProfileCPU( "HekiliDisplay" .. id .. ":OnEvent", d.OnEvent )

        function d:Activate()
            if not self.Active then
                self.Active = true

                self.NewRecommendations = true

                self.alphaCheck = 0
                self.auraTimer = 0
                self.glowTimer = 0
                self.recTimer = 0
                self.refreshTimer = 0
                self.targetTimer = 0

                self.lastUpdate = 0

                self:SetScript( "OnUpdate", self.OnUpdate )
                self:SetScript( "OnEvent", self.OnEvent )

                if not self.Initialized then
                    -- Show/Hide Overlay Glows.
                    self:RegisterEvent( "SPELL_ACTIVATION_OVERLAY_GLOW_SHOW" )
                    self:RegisterEvent( "SPELL_ACTIVATION_OVERLAY_GLOW_HIDE" )

                    -- Recalculate Alpha/Visibility.
                    for e in pairs( alphaUpdateEvents ) do
                        self:RegisterEvent( e )
                    end
                    if self.id == "Primary" or self.id == "Defensives" or self.id == "AOE" then
                        for e in pairs( recipientEvents ) do
                            if not alphaUpdateEvents[e] then self:RegisterEvent( e ) end
                        end
                    end

                    -- Recheck spell displays if spells have changed.
                    self:RegisterEvent( "SPELLS_CHANGED" )
                    self:RegisterEvent( "CURRENT_SPELL_CAST_CHANGED" )

                    -- Update keybindings.
                    for k in pairs( kbEvents ) do
                        self:RegisterEvent( k )
                    end

                    self.Initialized = true
                end

            end
        end

        function d:Deactivate()
            self.Active = false
            clearTargetReturn( self )
            clearUpkeep( self )

            self:SetScript( "OnUpdate", nil )
            self:SetScript( "OnEvent", nil )

            self.style.Clear( self )
            if self.truthOn then ns.UI.Truth.Clear( self ) end
            ns.UI.Truth.ClearHealthCue( self )
        end


        bindStyle( d, conf )
    end


    local dispActive = {}
    local listActive = {}
    local actsActive = {}

    function Hekili:UpdateDisplayVisibility()
        local profile = self.DB.profile
        local displays = ns.UI.Displays

        for key in pairs( dispActive ) do
            dispActive[ key ] = nil
        end

        for list in pairs( listActive ) do
            listActive[ list ] = nil
        end

        for a in pairs( actsActive ) do
            actsActive[ a ] = nil
        end

        local specEnabled = Status.specID

        if Registry.Specs()[ specEnabled ] then
            specEnabled = specEnabled and rawget( profile.specs, specEnabled )
            specEnabled = specEnabled and rawget( specEnabled, "enabled" ) or false
        else
            specEnabled = false
        end

        if profile.enabled and specEnabled then
            for i, display in pairs( profile.displays ) do
                if display.enabled then
                    if i == 'AOE' then
                        dispActive[i] = ( profile.toggles.mode.value == 'dual' or profile.toggles.mode.value == "reactive" ) and 1 or nil
                    elseif i == 'Interrupts' then
                        dispActive[i] = ( profile.toggles.interrupts.value and profile.toggles.interrupts.separate ) and 1 or nil
                    elseif i == 'Defensives' then
                        dispActive[i] = ( profile.toggles.defensives.value and profile.toggles.defensives.separate ) and 1 or nil
                    elseif i == 'Cooldowns' then
                        dispActive[i] = ( profile.toggles.cooldowns.value and profile.toggles.cooldowns.separate ) and 1 or nil
                    else
                        dispActive[i] = 1
                    end

                    if dispActive[i] == nil and self.Config then
                        dispActive[i] = 2
                    end

                    if dispActive[i] and displays[i] then
                        if not displays[i].Active then displays[i]:Activate() end
                        displays[i].NewRecommendations = true
                    end
                else
                    if displays[i] and displays[i].Active then
                        displays[i]:Deactivate()
                    end
                end
            end

            for packName, pack in pairs( profile.packs ) do
                if pack.spec == 0 or pack.spec == Status.specID then
                    for listName, list in pairs( pack.lists ) do
                        listActive[ packName .. ":" .. listName ] = true

                        -- NYI:  We can cache if abilities are disabled here as well to reduce checking in ProcessHooks.
                        for a, entry in ipairs( list ) do
                            if entry.enabled and entry.action then
                                actsActive[ packName .. ":" .. listName .. ":" .. a ] = true
                            end
                        end
                    end
                end
            end
        else
            for _, display in pairs( displays ) do
                if display.Active then
                    display:Deactivate()
                end
            end
        end

        for i, d in pairs( displays ) do
            d:UpdateAlpha()
        end
    end

    local SEQ_LINE = { sequence = true, strict_sequence = true, restart_sequence = true }

    function Hekili:ReviewPacks()
        local profile = self.DB.profile

        for list in pairs( listActive ) do
            listActive[ list ] = nil
        end

        for a in pairs( actsActive ) do
            actsActive[ a ] = nil
        end

        for packName, pack in pairs( profile.packs ) do
            if pack.spec == 0 or pack.spec == Status.specID then
                for listName, list in pairs( pack.lists ) do
                    listActive[ packName .. ":" .. listName ] = true

                    -- NYI:  We can cache if abilities are disabled here as well to reduce checking in ProcessHooks.
                    for a, entry in ipairs( list ) do
                        -- a sequence line is the engine's, not an ability (windows design v6 §6, Engine/Sim/Core.lua)
                        if entry.enabled and entry.action and ( Registry.Abilities()[ entry.action ] or SEQ_LINE[ entry.action ] ) then
                            actsActive[ packName .. ":" .. listName .. ":" .. a ] = true
                        end
                    end
                end
            end
        end
    end

    function Hekili:IsDisplayActive( display, config )
        if config then
            return dispActive[ display ] == 1
        end
        return dispActive[display] ~= nil
    end

    function Hekili:IsListActive( pack, list )
        return pack == "UseItems" or ( listActive[ pack .. ":" .. list ] == true )
    end

    function Hekili:IsActionActive( pack, list, action )
        return pack == "UseItems" or ( actsActive[ pack .. ":" .. list .. ":" .. action ] == true )
    end

end

-- Builds and maintains the visible UI elements.
-- Buttons (as frames) are never deleted, but should get reused effectively.

local builtIns = {
    "Primary", "AOE", "Cooldowns", "Interrupts", "Defensives"
}

function Hekili:BuildUI()
    if not Masque then
        Masque = LibStub( "Masque", true )

        if Masque then
            MasqueGroup = Masque:Group( addon )
            ns.UI.MasqueGroup = MasqueGroup -- classic's Build adds its buttons
        end
    end

    local LSM = LibStub( "LibSharedMedia-3.0" )

    ns.UI.Keyhandler = ns.UI.Keyhandler or CreateFrame( "Button", "Hekili_Keyhandler", UIParent )
    ns.UI.Keyhandler:RegisterForClicks( "AnyDown" )
    ns.UI.Keyhandler:SetScript( "OnClick", function( self, button, down )
        Hekili:FireToggle( button )
    end )
    Hekili:ProfileFrame( "KeyhandlerFrame", ns.UI.Keyhandler )

    local scaleFactor = self:GetScale()
    local mouseInteract = self.Pause

    -- Notification Panel
    local notif = self.DB.profile.notifications

    local f = ns.UI.Notification or CreateFrame( "Frame", "HekiliNotification", UIParent )
    Hekili:ProfileFrame( "HekiliNotification", f )

    f:SetSize( notif.width * scaleFactor, notif.height * scaleFactor )
    f:SetClampedToScreen( true )
    f:ClearAllPoints()
    f:SetPoint("CENTER", nil, "CENTER", notif.x, notif.y )

    f.Text = f.Text or f:CreateFontString( "HekiliNotificationText", "OVERLAY" )
    f.Text:SetAllPoints( f )
    f.Text:SetFont( LSM:Fetch( "font", notif.font ), notif.fontSize * scaleFactor, fontFlags( notif.fontStyle ) )
    f.Text:SetJustifyV("MIDDLE")
    f.Text:SetJustifyH("CENTER")
    f.Text:SetTextColor(1, 1, 1, 1)

    if not notif.enabled then f:Hide()
    else f.Text:SetText(nil); f:Show() end

    ns.UI.Notification = f
    -- End Notification Panel

    -- Displays
    for disp in pairs( self.DB.profile.displays ) do
        self:CreateDisplay( disp )
    end

    if MasqueGroup then
        MasqueGroup:ReSkin()
    end

    if Hekili.Config then
        ns.StartConfiguration(true)
    end
end

local T = ns.lib.Format.Tokens
local SyntaxColors = {}

function ns.primeTooltipColors()
    T = ns.lib.Format.Tokens
    --- Assigns a color to multiple tokens at once.
    local function Color(Code, ...)
        for Index = 1, select("#", ...) do
            SyntaxColors[select(Index, ...)] = Code
        end
    end
    Color( "|cffB266FF", T.KEYWORD ) -- Reserved Words

    Color( "|cffffffff", T.LEFTCURLY, T.RIGHTCURLY, T.LEFTBRACKET, T.RIGHTBRACKET, T.LEFTPAREN, T.RIGHTPAREN )

    Color( "|cffFF66FF", T.UNKNOWN,
        T.ADD,
        T.SUBTRACT,
        T.MULTIPLY,
        T.DIVIDE,
        T.POWER,
        T.MODULUS,
        T.CONCAT,
        T.VARARG,
        T.ASSIGNMENT,
        T.PERIOD,
        T.COMMA,
        T.SEMICOLON,
        T.COLON,
        T.SIZE,
        T.EQUALITY,
        T.NOTEQUAL,
        T.LT,
        T.LTE,
        T.GT,
        T.GTE )

    Color( "|cFFB2FF66", multiUnpack(ns.keys, ns.attr) )

    Color( "|cffFFFF00", T.NUMBER )
    Color( "|cff888888", T.STRING, T.STRING_LONG )
    Color( "|cff55cc55", T.COMMENT_SHORT, T.COMMENT_LONG )
    Color( "|cff55ddcc", -- Minimal standard Lua functions
        "assert",
        "error",
        "ipairs",
        "next",
        "pairs",
        "pcall",
        "print",
        "select",
        "tonumber",
        "tostring",
        "type",
        "unpack",
        -- Libraries
        "bit",
        "coroutine",
        "math",
        "string",
        "table"
    )
    Color( "|cffddaaff", -- Some of WoW's aliases for standard Lua functions
        -- math
        "abs",
        "ceil",
        "floor",
        "max",
        "min",
        -- string
        "format",
        "gsub",
        "strbyte",
        "strchar",
        "strconcat",
        "strfind",
        "strjoin",
        "strlower",
        "strmatch",
        "strrep",
        "strrev",
        "strsplit",
        "strsub",
        "strtrim",
        "strupper",
        "tostringall",
        -- table
        "sort",
        "tinsert",
        "tremove",
        "wipe" )
end


local SpaceLeft = {"(%()"}
local SpaceRight = {"(%))"}
local DoubleSpace = {"(!=)", "(~=)", "(>=*)", "(<=*)", "(&)", "(||)", "(+)", "(*)", "(-)", "(/)"}


local function Format(Code)
    for Index = 1, #SpaceLeft do
        Code = Code:gsub("%s-" .. SpaceLeft[Index] .. "%s-", " %1")
    end

    for Index = 1, #SpaceRight do
        Code = Code:gsub("%s-" .. SpaceRight[Index] .. "%s-", "%1 ")
    end

    for Index = 1, #DoubleSpace do
        Code = Code:gsub("%s-" .. DoubleSpace[Index] .. "%s-", " %1 ")
    end

    Code = Code:gsub("([^<>~!])(=+)", "%1 %2 ")
    Code = Code:gsub("%s+", " "):trim()
    return Code
end


local key_cache = setmetatable( {}, {
    __index = function( t, k )
        t[k] = k:gsub( "(%S+)%[(%d+)]", "%1.%2" )
        return t[k]
    end
})


function Hekili:ShowDiagnosticTooltip( q )
    if not q.actionName or not q.name then return end

    local tt = HekiliTooltip
    local fmt = ns.lib.Format

    tt:SetOwner( UIParent, "ANCHOR_CURSOR" )
    tt:SetText( q.name )
    tt:AddDoubleLine( q.listName .. " #" .. q.action, "+" .. ns.formatValue(round(q.time or 0, 2)), 1, 1, 1, 1, 1, 1 )

    if q.resources and q.resources[q.resource_type] then
        tt:AddDoubleLine(q.resource_type, ns.formatValue(q.resources[q.resource_type]), 1, 1, 1, 1, 1, 1)
    end

    if q.HookHeader or (q.HookScript and q.HookScript ~= "") then
        if q.HookHeader then
            tt:AddLine(" ")
            tt:AddLine(q.HookHeader)
        else
            tt:AddLine(" ")
            tt:AddLine(L["Hook Criteria"])
        end

        if q.HookScript and q.HookScript ~= "" then
            local Text = Format(q.HookScript)
            tt:AddLine(fmt.FormatCode(Text, 0, SyntaxColors), 1, 1, 1, 1)
        end

        if q.HookElements then
            local applied = false
            for k, v in orderedPairs(q.HookElements) do
                if not applied then
                    tt:AddLine(" ")
                    tt:AddLine(L["Values"])
                    applied = true
                end
                if not key_cache[k]:find( "safebool" ) and not key_cache[k]:find( "safenum" ) and not key_cache[k]:find( "ceil" ) and not key_cache[k]:find( "floor" ) then
                    tt:AddDoubleLine( key_cache[ k ], ns.formatValue(v), 1, 1, 1, 1, 1, 1)
                end
            end
        end
    end

    if q.ReadyScript and q.ReadyScript ~= "" then
        tt:AddLine(" ")
        tt:AddLine(L["Time Script"])

        tt:AddLine(fmt.FormatCode(q.ReadyScript, 0, SyntaxColors), 1, 1, 1, 1)

        if q.ReadyElements then
            tt:AddLine(L["Values"])
            for k, v in orderedPairs(q.ReadyElements) do
                if not key_cache[k]:find( "safebool" ) and not key_cache[k]:find( "safenum" ) and not key_cache[k]:find( "ceil" ) and not key_cache[k]:find( "floor" ) then
                    tt:AddDoubleLine( key_cache[ k ], ns.formatValue(v), 1, 1, 1, 1, 1, 1)
                end
            end
        end
    end

    if q.ActScript and q.ActScript ~= "" then
        tt:AddLine(" ")
        tt:AddLine(L["Action Criteria"])

        tt:AddLine(fmt.FormatCode(q.ActScript, 0, SyntaxColors), 1, 1, 1, 1)

        if q.ActElements then
            tt:AddLine(" ")
            tt:AddLine(L["Values"])
            for k, v in orderedPairs(q.ActElements) do
                if not key_cache[k]:find( "safebool" ) and not key_cache[k]:find( "safenum" ) and not key_cache[k]:find( "ceil" ) and not key_cache[k]:find( "floor" ) then
                    tt:AddDoubleLine( key_cache[ k ], ns.formatValue(v), 1, 1, 1, 1, 1, 1)
                end
            end
        end
    end

    if q.pack and q.listName and q.action then
        local entry = rawget( self.DB.profile.packs, q.pack )
        entry = entry and entry.lists[ q.listName ]
        entry = entry and entry[ q.action ]

        if entry and entry.description and entry.description:len() > 0 then
            tt:AddLine( " " )
            tt:AddLine( entry.description, 0, 0.7, 1, true )
        end
    end

    tt:SetMinimumWidth( 400 )
    tt:Show()
end

function Hekili:SaveCoordinates()
    for i in pairs(Hekili.DB.profile.displays) do
        local display = ns.UI.Displays[i]
        if display then
            local rel, x, y = select( 3, display:GetPoint() )

            self.DB.profile.displays[i].rel = "CENTER"
            self.DB.profile.displays[i].x = x
            self.DB.profile.displays[i].y = y
        end
    end

    self.DB.profile.notifications.x, self.DB.profile.notifications.y = select( 4, HekiliNotification:GetPoint() )
end
