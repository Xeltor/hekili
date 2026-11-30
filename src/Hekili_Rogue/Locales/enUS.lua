-- Locales/enUS.lua
-- The English string table of Hekili_Rogue (AceLocale-3.0, silent): every L[...] key its code uses, each its own text.
-- Written by tools/locales.py: do not edit. It loads first, so its NewLocale is the app's first (the one whose
-- `silent` counts): a key no table holds answers itself.

local L = LibStub("AceLocale-3.0"):NewLocale("Hekili_Rogue", "enUS", true, true)

-- Hekili_Rogue/Rogue.lua
L["Assassination"] = true
L["Combat"] = true
L["Subtlety"] = true
L["Always Behind"] = true
L["Allow attacks that require being behind the target when the addon cannot infer your position."] = true
L["Continuous Combat"] = true
L["Keep Slice and Dice on ordinary enemies when you expect to keep fighting between targets. Raid priorities are unchanged."] = true
L["Stun Spacing"] = true
L["Minimum seconds between our stun attempts on the same target. This conservative spacing is not a full diminishing-returns tracker. Zero disables spacing."] = true
L["Poison Reminders"] = true
L["Suggest poisons for uncoated weapons before combat, independently of the Potions toggle. Existing weapon coatings are kept."] = true
L["Automatic"] = true
L["Instant Poison"] = true
L["Deadly Poison"] = true
L["No Reminder"] = true
L["Main Hand Poison"] = true
L["Automatic uses Instant Poison. This preference only applies when the weapon is uncoated."] = true
L["Off Hand Poison"] = true
L["Automatic prefers Deadly Poison on durable targets and Instant Poison otherwise. This preference only applies when the weapon is uncoated."] = true
L["Rotation"] = true
L["Which abilities the priority recommends."] = true
L["Use Backstab"] = true
L["Builds combo points with Backstab, keeps Hemorrhage on the target and spends 4 combo points on Eviscerate, for a dagger in your main hand."] = true
L["Use Expose Armor"] = true
L["Keeps Expose Armor on the target and holds your other finishers while it needs refreshing, for when your raid assigns it to you."] = true
L["Start in Stealth"] = true
L["Recommends Stealth before the pull."] = true
L["Use Ambush Opener"] = true
L["Opens the fight with Ambush from Stealth, and uses Vanish to set up another Ambush. Does nothing with Use Vanish for Damage off."] = true
L["Use Vanish for Damage"] = true
L["Recommends Vanish during the fight for its damage, then Garrote from the stealth it gives. Off: neither."] = true
L["Prioritise Slice and Dice"] = true
L["Refreshes Slice and Dice before your damage finishers."] = true
L["Combat (wowsims.com)"] = true
L["Assassination (wowsims.com)"] = true
L["Subtlety (wowsims.com)"] = true
