-- tools/wowsims/specs/warrior_fury_2h.lua (RP-WAR, re-pin a4bb3482df, ruling D3): Fury 2H (wowsims.com)'s wowsims/forever
-- request and translation, upstream's two-handed Fury build (PreBiSFury2HBuild). Values from wowsims/forever (MIT,
-- https://github.com/wowsims/forever) ui/specs/warrior/dps/presets.ts at the pin: the Fury 2H APL (apls/fury_2h.apl.json),
-- Fury2HTalents (:155), PreBiSFury2HGear (:151), DefaultOptions (:203-212), OtherDefaults (:233-239). The rulings, tiers,
-- guard, leveling and extra lines are the Fury recipe's (warrior_fury.lua), the same class kit.
local recipe = dofile("tools/wowsims/specs/warrior_fury.lua")
recipe.pack = "Fury 2H (wowsims.com)"
recipe.name = "Fury 2H"
recipe.apl = "ui/specs/warrior/dps/apls/fury_2h.apl.json"
recipe.player.gear = "ui/specs/warrior/dps/gear_sets/prebis_fury_2h.gear.json"
recipe.player.talentsString = "30303213032-050500350122110231"
return recipe
