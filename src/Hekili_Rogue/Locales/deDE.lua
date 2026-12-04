-- Locales/deDE.lua
-- German (deDE) translation of Hekili Forever (Hekili_Rogue). Written by tools/locales.py, which keeps the translations and adds
-- new text as it appears: only edit the L[...] lines, other changes here are lost.
--
-- To translate a line, remove the "-- " in front and type the translation between the empty quotes:
--     -- L["Reset"] = ""
-- becomes
--     L["Reset"] = "..."
-- The key in L["..."] is the English text: leave it exactly as it is. Untranslated lines show in English. Keep every
-- format code (%s, %d, %.1f...), colour (|cFFFFD100...|r), texture (|T...|t) and line break (\n) of the English text.

local L = LibStub("AceLocale-3.0"):NewLocale("Hekili_Rogue", "deDE")
if not L then
    return
end

-- Hekili_Rogue/Rogue.lua
L["Assassination"] = "Meucheln"
L["Combat"] = "Kampf"
L["Subtlety"] = "Täuschung"
-- L["Always Behind"] = ""
L["Allow attacks that require being behind the target when the addon cannot infer your position."] = "Erlaubt Angriffe, die eine Position hinter dem Ziel erfordern, wenn das Addon deine Position nicht erkennen kann."
-- L["Continuous Combat"] = ""
L["Keep Slice and Dice on ordinary enemies when you expect to keep fighting between targets. Raid priorities are unchanged."] = "Hält Zerhäckseln bei gewöhnlichen Gegnern aufrecht, wenn du nach einem Zielwechsel voraussichtlich weiterkämpfst. Die Prioritäten im Schlachtzug bleiben unverändert."
-- L["Stun Spacing"] = ""
L["Minimum seconds between our stun attempts on the same target. This conservative spacing is not a full diminishing-returns tracker. Zero disables spacing."] = "Mindestabstand in Sekunden zwischen deinen Betäubungsversuchen am selben Ziel. Diese vorsichtige Sperre erfasst die abnehmende Wirksamkeit von Betäubungen nur teilweise. Bei 0 entfällt der Mindestabstand."
-- L["Poison Reminders"] = ""
L["Suggest poisons for uncoated weapons before combat, independently of the Potions toggle. Existing weapon coatings are kept."] = "Empfiehlt vor dem Kampf Gifte für Waffen ohne Beschichtung, unabhängig von der Einstellung „Tränke“. Vorhandene Waffenbeschichtungen bleiben erhalten."
-- L["Automatic"] = ""
-- L["Instant Poison"] = ""
-- L["Deadly Poison"] = ""
-- L["No Reminder"] = ""
-- L["Main Hand Poison"] = ""
L["Automatic uses Instant Poison. This preference only applies when the weapon is uncoated."] = "„Automatisch“ verwendet Sofort wirkendes Gift. Diese Einstellung gilt nur für Waffen ohne Beschichtung."
-- L["Off Hand Poison"] = ""
L["Automatic prefers Deadly Poison on durable targets and Instant Poison otherwise. This preference only applies when the weapon is uncoated."] = "„Automatisch“ bevorzugt bei zähen Gegnern Tödliches Gift und verwendet sonst Sofort wirkendes Gift. Diese Einstellung gilt nur für Waffen ohne Beschichtung."
L["Rotation"] = "Rotation"
L["Which abilities the priority recommends."] = "Welche Fähigkeiten die Priorität empfiehlt."
L["Use {spell:53}"] = "{spell:53} verwenden"
L["Builds combo points with {spell:53}, keeps {spell:16511} on the target and spends 4 combo points on {spell:2098}, for a dagger in your main hand."] = "Baut Combopunkte mit {spell:53} auf, hält {spell:16511} auf dem Ziel und gibt 4 Combopunkte für {spell:2098} aus, für einen Dolch in deiner Waffenhand."
L["Use {spell:8647}"] = "{spell:8647} verwenden"
L["Keeps {spell:8647} on the target and holds your other finishers while it needs refreshing, for when your raid assigns it to you."] = "Hält {spell:8647} auf dem Ziel und hält deine anderen Finishing Moves zurück, solange es erneuert werden muss, für den Fall, dass dein Schlachtzug es dir zuweist."
L["Start in {spell:1784}"] = "In {spell:1784} beginnen"
L["Recommends {spell:1784} before the pull."] = "Empfiehlt {spell:1784} vor dem Pull."
L["Use {spell:8676} Opener"] = "{spell:8676} als Eröffnung"
L["Opens the fight with {spell:8676} when you start in {spell:1784}. While on, {spell:1856} is not used for damage."] = "Eröffnet den Kampf mit {spell:8676}, wenn du in {spell:1784} beginnst. Solange aktiv, wird {spell:1856} nicht für Schaden genutzt."
L["Use {spell:1856} for Damage"] = "{spell:1856} für Schaden verwenden"
L["Recommends {spell:1856} during the fight for its damage, then {spell:8676} from the {spell:1784} it gives with {spell:14079}; without it, {spell:703} only if its effect is not already on the target. Off: neither."] = "Empfiehlt {spell:1856} im Kampf für seinen Schaden, danach in {spell:1784}, die es dir verschafft, {spell:8676} mit dem Talent {spell:14079}; ohne es {spell:703} nur, wenn der Effekt nicht schon auf dem Ziel aktiv ist. Aus: beides nicht."
L["Prioritise {spell:5171}"] = "{spell:5171} bevorzugen"
L["Refreshes {spell:5171} before your damage finishers."] = "Erneuert {spell:5171} vor deinen Schadens-Finishing-Moves."
L["Combat (wowsims.com)"] = "Kampf (wowsims.com)"
L["Assassination (wowsims.com)"] = "Meucheln (wowsims.com)"
L["Subtlety (wowsims.com)"] = "Täuschung (wowsims.com)"
