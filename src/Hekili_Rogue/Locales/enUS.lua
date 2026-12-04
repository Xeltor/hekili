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
L["Use {spell:53}"] = true
L["Builds combo points with {spell:53}, keeps {spell:16511} on the target and spends 4 combo points on {spell:2098}, for a dagger in your main hand."] = true
L["Use {spell:8647}"] = true
L["Keeps {spell:8647} on the target and holds your other finishers while it needs refreshing, for when your raid assigns it to you."] = true
L["Start in {spell:1784}"] = true
L["Recommends {spell:1784} before the pull."] = true
L["Use {spell:8676} Opener"] = true
L["Opens the fight with {spell:8676} when you start in {spell:1784}. While on, {spell:1856} is not used for damage."] = true
L["Use {spell:1856} for Damage"] = true
L["Recommends {spell:1856} during the fight for its damage, then {spell:8676} from the {spell:1784} it gives with {spell:14079}; without it, {spell:703} only if its effect is not already on the target. Off: neither."] = true
L["Prioritise {spell:5171}"] = true
L["Refreshes {spell:5171} before your damage finishers."] = true
L["Combat (wowsims.com)"] = true
L["Assassination (wowsims.com)"] = true
L["Subtlety (wowsims.com)"] = true
