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
L["Use Backstab"] = "Meucheln verwenden"
L["Builds combo points with Backstab, keeps Hemorrhage on the target and spends 4 combo points on Eviscerate, for a dagger in your main hand."] = "Baut Combopunkte mit Meucheln auf, hält Blutsturz auf dem Ziel und gibt 4 Combopunkte für Ausweiden aus, für einen Dolch in deiner Waffenhand."
L["Use Expose Armor"] = "Rüstung schwächen verwenden"
L["Keeps Expose Armor on the target and holds your other finishers while it needs refreshing, for when your raid assigns it to you."] = "Hält Rüstung schwächen auf dem Ziel und hält deine anderen Finishing Moves zurück, solange es erneuert werden muss, für den Fall, dass dein Schlachtzug es dir zuweist."
L["Start in Stealth"] = "In Verstohlenheit beginnen"
L["Recommends Stealth before the pull."] = "Empfiehlt Verstohlenheit vor dem Pull."
L["Use Ambush Opener"] = "Hinterhalt als Eröffnung"
L["Opens the fight with Ambush from Stealth, and uses Vanish to set up another Ambush. Does nothing with Use Vanish for Damage off."] = "Eröffnet den Kampf mit Hinterhalt aus der Verstohlenheit und nutzt Verschwinden für einen weiteren Hinterhalt. Wirkungslos, wenn Verschwinden für Schaden verwenden aus ist."
L["Use Vanish for Damage"] = "Verschwinden für Schaden verwenden"
L["Recommends Vanish during the fight for its damage, then Garrote from the stealth it gives. Off: neither."] = "Empfiehlt Verschwinden im Kampf für seinen Schaden, danach Erdrosseln aus der so gewonnenen Verstohlenheit. Aus: beides nicht."
L["Prioritise Slice and Dice"] = "Zerhäckseln bevorzugen"
L["Refreshes Slice and Dice before your damage finishers."] = "Erneuert Zerhäckseln vor deinen Schadens-Finishing-Moves."
L["Combat (wowsims.com)"] = "Kampf (wowsims.com)"
L["Assassination (wowsims.com)"] = "Meucheln (wowsims.com)"
L["Subtlety (wowsims.com)"] = "Täuschung (wowsims.com)"

-- No longer used (the English changed or went away): reuse or delete
L["Opens the fight with Ambush from Stealth, and uses Vanish to set up another Ambush."] = "Eröffnet den Kampf mit Hinterhalt aus der Verstohlenheit und nutzt Verschwinden für einen weiteren Hinterhalt."
L["Recommends Vanish during the fight for its damage."] = "Empfiehlt Verschwinden im Kampf für seinen Schaden."
